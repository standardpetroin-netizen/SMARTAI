/**
 * Every request body this app parses is UTF-8 JSON, so the edge bundle swaps
 * iconv-lite for a UTF-8 decoder. The real package registers Node stream
 * extensions through a CommonJS pattern that does not survive ESM bundling.
 *
 * raw-body calls decoder.write(chunk) and expects the decoded string back, so
 * this mirrors iconv-lite's decoder interface rather than a Node Transform.
 */
import { StringDecoder } from 'node:string_decoder';

class Utf8Decoder {
  private decoder = new StringDecoder('utf8');

  write(chunk: unknown): string {
    if (chunk === null || chunk === undefined) return '';
    if (typeof chunk === 'string') return chunk;
    return this.decoder.write(chunk as Uint8Array);
  }

  end(chunk?: unknown): string {
    const tail = chunk === null || chunk === undefined ? '' : this.write(chunk);
    return tail + this.decoder.end();
  }
}

export function encodingExists(): boolean {
  return true;
}

export function getDecoder(): Utf8Decoder {
  return new Utf8Decoder();
}

export function getEncoder(): Utf8Decoder {
  return new Utf8Decoder();
}

export function decode(buffer: Uint8Array): string {
  return Buffer.from(buffer).toString('utf8');
}

export function encode(value: string): Buffer {
  return Buffer.from(value, 'utf8');
}

export const supportsStreams = false;

export default { encodingExists, getDecoder, getEncoder, decode, encode, supportsStreams };
