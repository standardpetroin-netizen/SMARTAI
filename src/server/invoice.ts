import { querySql } from './db.js';
import { BILL_TYPES } from './access.js';
import { paymentAccountOf, receiptForBill } from './payments.js';

/**
 * The invoice a resident downloads.
 *
 * OWNER 17 Dec: "invoices download v ho sake". A paid invoice is a real PDF file, generated
 * on the server with no dependency, so the same link works in the app, on the website and in
 * a WhatsApp forward. It carries the receipt number, the society, the flat and what was paid.
 */

type Op = string;

/** A4, in points. */
const PAGE_W = 595;
const PAGE_H = 842;

/** PDF strings are Latin-1 and bracket sensitive; the rupee sign is written as "Rs.". */
function esc(value: string): string {
  return String(value ?? '')
    .replace(/₹/g, 'Rs. ')
    .replace(/[\u2018\u2019]/g, "'")
    .replace(/[\u201C\u201D]/g, '"')
    .replace(/[\u2013\u2014]/g, '-')
    .replace(/[^\x20-\x7E]/g, '')
    .replace(/\\/g, '\\\\')
    .replace(/\(/g, '\\(')
    .replace(/\)/g, '\\)');
}

class Pdf {
  private ops: Op[] = [];

  rect(x: number, y: number, w: number, h: number, rgb: [number, number, number]): this {
    this.ops.push(`${rgb[0]} ${rgb[1]} ${rgb[2]} rg ${x} ${y} ${w} ${h} re f`);
    return this;
  }

  rule(x: number, y: number, w: number, rgb: [number, number, number], weight = 0.8): this {
    this.ops.push(`${rgb[0]} ${rgb[1]} ${rgb[2]} RG ${weight} w ${x} ${y} m ${x + w} ${y} l S`);
    return this;
  }

  text(
    x: number,
    y: number,
    size: number,
    font: 'F1' | 'F2',
    value: string,
    rgb: [number, number, number] = [0.1, 0.12, 0.16]
  ): this {
    this.ops.push(
      `BT ${rgb[0]} ${rgb[1]} ${rgb[2]} rg /${font} ${size} Tf 1 0 0 1 ${x} ${y} Tm (${esc(value)}) Tj ET`
    );
    return this;
  }

  build(): Buffer {
    const content = this.ops.join('\n');
    const objects: string[] = [
      '<< /Type /Catalog /Pages 2 0 R >>',
      '<< /Type /Pages /Kids [3 0 R] /Count 1 >>',
      `<< /Type /Page /Parent 2 0 R /MediaBox [0 0 ${PAGE_W} ${PAGE_H}] /Resources << /Font << /F1 5 0 R /F2 6 0 R >> >> /Contents 4 0 R >>`,
      `<< /Length ${Buffer.byteLength(content, 'latin1')} >>\nstream\n${content}\nendstream`,
      '<< /Type /Font /Subtype /Type1 /BaseFont /Helvetica /Encoding /WinAnsiEncoding >>',
      '<< /Type /Font /Subtype /Type1 /BaseFont /Helvetica-Bold /Encoding /WinAnsiEncoding >>',
    ];

    let pdf = '%PDF-1.4\n';
    const offsets: number[] = [];
    objects.forEach((body, index) => {
      offsets.push(Buffer.byteLength(pdf, 'latin1'));
      pdf += `${index + 1} 0 obj\n${body}\nendobj\n`;
    });
    const xrefAt = Buffer.byteLength(pdf, 'latin1');
    pdf += `xref\n0 ${objects.length + 1}\n0000000000 65535 f \n`;
    for (const offset of offsets) {
      pdf += `${String(offset).padStart(10, '0')} 00000 n \n`;
    }
    pdf += `trailer\n<< /Size ${objects.length + 1} /Root 1 0 R >>\nstartxref\n${xrefAt}\n%%EOF\n`;
    return Buffer.from(pdf, 'latin1');
  }
}

function prettyDate(iso: string): string {
  const date = iso ? new Date(iso) : new Date();
  if (Number.isNaN(date.getTime())) return iso || '-';
  const months = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];
  const hour = date.getHours() % 12 === 0 ? 12 : date.getHours() % 12;
  const minute = String(date.getMinutes()).padStart(2, '0');
  return `${date.getDate()} ${months[date.getMonth()]} ${date.getFullYear()}, ${hour}:${minute} ${date.getHours() >= 12 ? 'PM' : 'AM'}`;
}

function amount(value: number): string {
  return `Rs. ${Number(value || 0).toLocaleString('en-IN', { maximumFractionDigits: 2 })}`;
}

async function societyName(societyId: string): Promise<string> {
  const rows = await querySql(`SELECT name FROM societies WHERE id = ? LIMIT 1`, [societyId]);
  const name = rows[0] ? String((rows[0] as Record<string, unknown>).name || '') : '';
  return name || 'Society';
}

/** Builds the PDF for one bill. Returns null when that bill has no receipt yet. */
export async function invoicePdfForBill(societyId: string, billId: string): Promise<Buffer | null> {
  const receipt = await receiptForBill(societyId, billId);
  if (!receipt) return null;
  return invoicePdf(receipt);
}

export async function invoicePdf(receipt: {
  receipt_no: string;
  society_id: string;
  unit: string;
  resident_name: string;
  bill_type: string;
  bill_label?: string;
  provider: string;
  reference: string;
  amount: number;
  method: string;
  payment_ref: string;
  transaction_id: string;
  paid_at: string;
}): Promise<Buffer> {
  const society = await societyName(receipt.society_id);
  const account = await paymentAccountOf(receipt.society_id);
  const label = receipt.bill_label || BILL_TYPES[receipt.bill_type] || receipt.bill_type;

  const pdf = new Pdf();
  const ink: [number, number, number] = [0.06, 0.09, 0.16];
  const muted: [number, number, number] = [0.42, 0.46, 0.53];
  const white: [number, number, number] = [1, 1, 1];
  const emerald: [number, number, number] = [0.06, 0.62, 0.42];

  // Header band
  pdf.rect(0, PAGE_H - 108, PAGE_W, 108, [0.02, 0.05, 0.11]);
  pdf.rect(0, PAGE_H - 112, PAGE_W, 4, [0.13, 0.75, 0.85]);
  pdf.text(44, PAGE_H - 52, 20, 'F2', society, white);
  pdf.text(44, PAGE_H - 72, 9, 'F1', 'Smart living operations platform', [0.55, 0.65, 0.75]);
  pdf.text(44, PAGE_H - 92, 11, 'F2', 'PAID INVOICE', [0.13, 0.75, 0.85]);
  pdf.text(PAGE_W - 210, PAGE_H - 52, 10, 'F1', 'Receipt number', [0.55, 0.65, 0.75]);
  pdf.text(PAGE_W - 210, PAGE_H - 70, 13, 'F2', receipt.receipt_no, white);
  pdf.text(PAGE_W - 210, PAGE_H - 90, 9, 'F1', prettyDate(receipt.paid_at), [0.55, 0.65, 0.75]);

  // Amount panel
  pdf.rect(44, PAGE_H - 210, PAGE_W - 88, 76, [0.94, 0.98, 0.96]);
  pdf.text(60, PAGE_H - 158, 10, 'F1', 'Amount received', muted);
  pdf.text(60, PAGE_H - 186, 26, 'F2', amount(receipt.amount), emerald);
  pdf.rect(PAGE_W - 190, PAGE_H - 186, 118, 26, [0.06, 0.62, 0.42]);
  pdf.text(PAGE_W - 176, PAGE_H - 178, 12, 'F2', 'PAID', white);

  // Detail rows
  const rows: Array<[string, string]> = [
    ['Flat', receipt.unit || '-'],
    ['Resident', receipt.resident_name || '-'],
    ['Bill', label],
    ['Biller', receipt.provider || 'Society'],
    ['Bill reference', receipt.reference || '-'],
    ['Payment method', receipt.method || 'UPI'],
    ['Payment reference', receipt.payment_ref || receipt.transaction_id || '-'],
    ['Paid on', prettyDate(receipt.paid_at)],
  ];
  let y = PAGE_H - 248;
  for (const [key, value] of rows) {
    pdf.text(48, y, 9.5, 'F1', key, muted);
    pdf.text(196, y, 10.5, 'F2', value, ink);
    pdf.rule(48, y - 8, PAGE_W - 96, [0.88, 0.9, 0.93], 0.5);
    y -= 26;
  }

  // Where the money landed
  y -= 8;
  pdf.text(48, y, 10, 'F2', 'Paid to the society account', ink);
  y -= 16;
  const accountRows: Array<[string, string]> = [];
  if (account.payee_name) accountRows.push(['Payee', account.payee_name]);
  if (account.upi_id) accountRows.push(['UPI id', account.upi_id]);
  if (account.bank_name) accountRows.push(['Bank', account.bank_name]);
  if (account.account_no) accountRows.push(['Account', account.account_no]);
  if (account.ifsc) accountRows.push(['IFSC', account.ifsc]);
  if (accountRows.length === 0) accountRows.push(['Account', 'Collected at the society office']);
  for (const [key, value] of accountRows) {
    pdf.text(48, y, 9.5, 'F1', key, muted);
    pdf.text(196, y, 10, 'F1', value, ink);
    y -= 15;
  }

  // Footer
  pdf.rule(48, 96, PAGE_W - 96, [0.85, 0.87, 0.9], 0.6);
  pdf.text(48, 80, 8.5, 'F1', 'Computer generated receipt. No signature required.', muted);
  pdf.text(48, 66, 8.5, 'F1', `Receipt ${receipt.receipt_no} is stored against flat ${receipt.unit || '-'} and can be downloaded again any time.`, muted);
  pdf.text(48, 52, 8.5, 'F1', 'Generated by smartaisociety.com', [0.13, 0.45, 0.75]);

  return pdf.build();
}
