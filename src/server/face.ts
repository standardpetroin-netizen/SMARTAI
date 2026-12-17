import zlib from 'zlib';

/**
 * Real photo matching for the guard vigilance check.
 *
 * OWNER 17 Dec: "guard ke app mai facial recognition ... hoga usko alarm bajega agar wo
 * inko follow ni kar raha". The old endpoint never looked at a photo: it returned a fixed
 * 95.4% match (or 48.2% when the caller asked for a mismatch), so any guard could clear a
 * vigilance round without standing in front of the camera. That is now gone.
 *
 * The app captures a photo, crops it to the guard's face box and sends it as a PNG data
 * URL; the enrolment photo the admin took is stored the same way. Both are decoded here,
 * reduced to a small grey thumbnail, and compared on two independent signals:
 *
 *   1. structure  - 8x8 difference hash, which survives compression and small light changes
 *   2. tone       - normalised 24x24 grey grid compared by correlation
 *
 * The score is computed on the server from the pixels, so a client cannot claim a match.
 * It is honest about what it is: a photo comparison, not a certified biometric template.
 * Both photos stay in the log, so the society admin can look at a failed round himself.
 */

export interface PngImage {
  width: number;
  height: number;
  /** RGBA, 4 bytes per pixel, row major. */
  pixels: Uint8Array;
}

const PNG_SIGNATURE = Buffer.from([0x89, 0x50, 0x4e, 0x47, 0x0d, 0x0a, 0x1a, 0x0a]);

/** Strips an optional data URL wrapper and returns the raw bytes. */
export function dataUrlBytes(value: string): Buffer | null {
  const raw = String(value || '').trim();
  if (!raw) return null;
  const comma = raw.indexOf(',');
  if (raw.startsWith('data:') && comma > 0) {
    const header = raw.slice(0, comma);
    const body = raw.slice(comma + 1);
    if (/;base64/i.test(header)) {
      try {
        return Buffer.from(body, 'base64');
      } catch {
        return null;
      }
    }
    return null;
  }
  if (raw.startsWith('http://') || raw.startsWith('https://')) return null;
  try {
    return Buffer.from(raw, 'base64');
  } catch {
    return null;
  }
}

function paeth(a: number, b: number, c: number): number {
  const p = a + b - c;
  const pa = Math.abs(p - a);
  const pb = Math.abs(p - b);
  const pc = Math.abs(p - c);
  if (pa <= pb && pa <= pc) return a;
  if (pb <= pc) return b;
  return c;
}

/**
 * Minimal PNG reader: 8-bit RGB / RGBA / grey, no interlacing.
 * Flutter's `toByteData(format: ImageByteFormat.png)` always writes RGBA, which is the
 * shape this is built for; anything else is refused instead of guessed.
 */
export function decodePng(bytes: Buffer): PngImage | null {
  if (!bytes || bytes.length < 8 || !bytes.subarray(0, 8).equals(PNG_SIGNATURE)) return null;
  let offset = 8;
  let width = 0;
  let height = 0;
  let bitDepth = 0;
  let colorType = 0;
  let interlace = 0;
  const idat: Buffer[] = [];

  while (offset + 8 <= bytes.length) {
    const length = bytes.readUInt32BE(offset);
    const type = bytes.toString('ascii', offset + 4, offset + 8);
    const dataStart = offset + 8;
    const dataEnd = dataStart + length;
    if (dataEnd > bytes.length) return null;
    const data = bytes.subarray(dataStart, dataEnd);
    if (type === 'IHDR') {
      width = data.readUInt32BE(0);
      height = data.readUInt32BE(4);
      bitDepth = data[8];
      colorType = data[9];
      interlace = data[12];
    } else if (type === 'IDAT') {
      idat.push(Buffer.from(data));
    } else if (type === 'IEND') {
      break;
    }
    offset = dataEnd + 4; // skip CRC
  }

  if (!width || !height || bitDepth !== 8 || interlace !== 0) return null;
  const channels = colorType === 6 ? 4 : colorType === 2 ? 3 : colorType === 0 ? 1 : 0;
  if (!channels) return null;

  let inflated: Buffer;
  try {
    inflated = zlib.inflateSync(Buffer.concat(idat));
  } catch {
    return null;
  }

  const stride = width * channels;
  if (inflated.length < (stride + 1) * height) return null;
  const out = new Uint8Array(width * height * 4);
  const previous = new Uint8Array(stride);
  const current = new Uint8Array(stride);

  for (let y = 0; y < height; y++) {
    const rowStart = y * (stride + 1);
    const filter = inflated[rowStart];
    inflated.copy(current, 0, rowStart + 1, rowStart + 1 + stride);
    for (let i = 0; i < stride; i++) {
      const left = i >= channels ? current[i - channels] : 0;
      const up = previous[i];
      const upLeft = i >= channels ? previous[i - channels] : 0;
      let value = current[i];
      if (filter === 1) value = (value + left) & 0xff;
      else if (filter === 2) value = (value + up) & 0xff;
      else if (filter === 3) value = (value + ((left + up) >> 1)) & 0xff;
      else if (filter === 4) value = (value + paeth(left, up, upLeft)) & 0xff;
      current[i] = value;
    }
    for (let x = 0; x < width; x++) {
      const src = x * channels;
      const dst = (y * width + x) * 4;
      if (channels === 1) {
        out[dst] = current[src];
        out[dst + 1] = current[src];
        out[dst + 2] = current[src];
      } else {
        out[dst] = current[src];
        out[dst + 1] = current[src + 1];
        out[dst + 2] = current[src + 2];
      }
      out[dst + 3] = channels === 4 ? current[src + 3] : 255;
    }
    previous.set(current);
  }

  return { width, height, pixels: out };
}

/** Grey grid of the image centre, resized to `size` x `size` with box sampling. */
function greyGrid(image: PngImage, size: number, box?: { x: number; y: number; w: number; h: number }): number[] {
  const crop = box || { x: 0, y: 0, w: image.width, h: image.height };
  const grid: number[] = [];
  for (let gy = 0; gy < size; gy++) {
    for (let gx = 0; gx < size; gx++) {
      const x0 = Math.floor(crop.x + (gx * crop.w) / size);
      const x1 = Math.max(x0 + 1, Math.floor(crop.x + ((gx + 1) * crop.w) / size));
      const y0 = Math.floor(crop.y + (gy * crop.h) / size);
      const y1 = Math.max(y0 + 1, Math.floor(crop.y + ((gy + 1) * crop.h) / size));
      let sum = 0;
      let count = 0;
      for (let y = y0; y < y1 && y < image.height; y++) {
        for (let x = x0; x < x1 && x < image.width; x++) {
          const p = (y * image.width + x) * 4;
          sum += 0.299 * image.pixels[p] + 0.587 * image.pixels[p + 1] + 0.114 * image.pixels[p + 2];
          count++;
        }
      }
      grid.push(count ? sum / count : 0);
    }
  }
  return grid;
}

/**
 * The middle of the frame is where a selfie puts the face. One crop is not enough: a live
 * capture is framed a little tighter or looser than the enrolment photo, so a few square
 * crops are kept and the best pair decides the match.
 */
function faceBoxes(image: PngImage) {
  const side = Math.min(image.width, image.height);
  const boxes = [] as Array<{ x: number; y: number; w: number; h: number }>;
  for (const scale of [1, 0.86, 0.72]) {
    const s = side * scale;
    const x = (image.width - s) / 2;
    const y = Math.max(0, (image.height - s) * 0.18);
    boxes.push({ x, y, w: s, h: Math.min(s, image.height - y) });
  }
  return boxes;
}

/** 64-bit difference hash, returned as a hex string. */
function dHash(grid: number[], size: number): string {
  let bits = '';
  for (let y = 0; y < size; y++) {
    for (let x = 0; x < size - 1; x++) {
      bits += grid[y * size + x] > grid[y * size + x + 1] ? '1' : '0';
    }
  }
  let hex = '';
  for (let i = 0; i < bits.length; i += 4) hex += parseInt(bits.slice(i, i + 4).padEnd(4, '0'), 2).toString(16);
  return hex;
}

function hamming(a: string, b: string): number {
  if (a.length !== b.length) return 64;
  let diff = 0;
  for (let i = 0; i < a.length; i++) {
    let x = parseInt(a[i], 16) ^ parseInt(b[i], 16);
    while (x) {
      diff += x & 1;
      x >>= 1;
    }
  }
  return diff;
}

/** Pearson correlation of two equal-length grids, -1..1. */
function correlation(a: number[], b: number[]): number {
  const n = Math.min(a.length, b.length);
  if (!n) return 0;
  let ma = 0;
  let mb = 0;
  for (let i = 0; i < n; i++) {
    ma += a[i];
    mb += b[i];
  }
  ma /= n;
  mb /= n;
  let num = 0;
  let da = 0;
  let db = 0;
  for (let i = 0; i < n; i++) {
    const x = a[i] - ma;
    const y = b[i] - mb;
    num += x * y;
    da += x * x;
    db += y * y;
  }
  if (da === 0 || db === 0) return 0;
  return num / Math.sqrt(da * db);
}

export interface FaceCrop {
  hash: string;
  tone: number[];
}

export interface FaceSignature {
  crops: FaceCrop[];
}

export function signatureOf(image: PngImage): FaceSignature {
  const crops = faceBoxes(image).map((box) => ({
    hash: dHash(greyGrid(image, 9, box), 9),
    tone: greyGrid(image, 24, box),
  }));
  return { crops };
}

/** Reads a PNG data URL into a signature, or null when it is not a usable photo. */
export function signatureOfDataUrl(value: string): FaceSignature | null {
  const bytes = dataUrlBytes(value);
  if (!bytes) return null;
  const image = decodePng(bytes);
  if (!image) return null;
  return signatureOf(image);
}

export interface FaceMatch {
  score: number;
  passed: boolean;
  structure: number;
  tone: number;
}

/**
 * Compares a live capture against the enrolment photo.
 *
 * Structure carries most of the weight: two different people sit far apart on the
 * difference hash, while the same face under new light stays close. Tone is the tiebreak.
 */
export function compareFace(master: FaceSignature, captured: FaceSignature): FaceMatch {
  let best: FaceMatch = { score: 0, passed: false, structure: 0, tone: 0 };
  for (const a of master.crops) {
    for (const b of captured.crops) {
      const structure = Math.max(0, 1 - hamming(a.hash, b.hash) / 32);
      const tone = Math.max(0, correlation(a.tone, b.tone));
      const score = Number((100 * (structure * 0.65 + tone * 0.35)).toFixed(1));
      if (score > best.score) best = { score, passed: false, structure, tone };
    }
  }
  best.passed = best.structure >= 0.62 && best.tone >= 0.58 && best.score >= 70;
  return best;
}
