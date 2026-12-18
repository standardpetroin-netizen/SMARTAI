/**
 * Razorpay checkout for the website.
 *
 * OWNER 18 Dec 2026: "integrate Razorpay now to whole system from flutter app and site both
 * wherever payment is required". The website used to show a payment screen and then invent an
 * order id after a setTimeout, which meant nothing was ever charged. This is the real thing:
 * the server prices the payment, Razorpay's own checkout collects it, and the server verifies the
 * signature and confirms the payment with Razorpay before a bill is marked paid.
 */

type RazorpayHandlerResponse = {
  razorpay_payment_id: string;
  razorpay_order_id: string;
  razorpay_signature: string;
};

type RazorpayOptions = {
  key: string;
  order_id: string;
  amount: number;
  currency: string;
  name: string;
  description?: string;
  prefill?: { name?: string; email?: string; contact?: string };
  notes?: Record<string, string>;
  theme?: { color?: string };
  handler: (response: RazorpayHandlerResponse) => void;
  modal?: { ondismiss?: () => void };
};

type RazorpayInstance = {
  open: () => void;
  on: (event: string, handler: (response: { error?: { description?: string } }) => void) => void;
};

declare global {
  interface Window {
    Razorpay?: new (options: RazorpayOptions) => RazorpayInstance;
  }
}

export type PayPurpose = 'bill' | 'amenity' | 'platform_plan';

export interface PayRequest {
  purpose: PayPurpose;
  /** Bill id, invoice id, booking id, or nothing for the plan. */
  refId?: string;
  unit?: string;
  flats?: number;
  societyId?: string;
  name?: string;
  email?: string;
  phone?: string;
  source?: string;
}

export interface PayResult {
  ok: boolean;
  cancelled?: boolean;
  error?: string;
  orderRef?: string;
  paymentId?: string;
  receiptNo?: string | null;
  amountInr?: number;
}

interface CreatedOrder {
  order_ref: string;
  rzp_order_id: string;
  key_id: string;
  amount_paise: number;
  amount_inr: number;
  label: string;
  mode: string;
  owner: string;
}

let scriptPromise: Promise<void> | null = null;

/** checkout.js is loaded once per page, on demand, so the site stays light until someone pays. */
function loadCheckout(): Promise<void> {
  if (window.Razorpay) return Promise.resolve();
  if (!scriptPromise) {
    scriptPromise = new Promise<void>((resolve, reject) => {
      const script = document.createElement('script');
      script.src = 'https://checkout.razorpay.com/v1/checkout.js';
      script.async = true;
      script.onload = () => resolve();
      script.onerror = () => {
        scriptPromise = null;
        reject(new Error('Could not load the Razorpay checkout. Check the connection and try again.'));
      };
      document.head.appendChild(script);
    });
  }
  return scriptPromise;
}

function headers(societyId?: string): Record<string, string> {
  const h: Record<string, string> = { 'Content-Type': 'application/json' };
  if (societyId) h['x-colony-id'] = societyId;
  return h;
}

/**
 * Opens Razorpay and resolves only when the server has confirmed the money.
 * `cancelled` is separate from `ok:false` so a closed window is not shown as a failure.
 */
export async function payWithRazorpay(request: PayRequest): Promise<PayResult> {
  try {
    await loadCheckout();
  } catch (err) {
    return { ok: false, error: (err as Error).message };
  }

  let order: CreatedOrder;
  try {
    const res = await fetch('/api/payments/razorpay/order', {
      method: 'POST',
      headers: headers(request.societyId),
      body: JSON.stringify({
        purpose: request.purpose,
        ref_id: request.refId,
        unit: request.unit,
        flats: request.flats,
        name: request.name,
        email: request.email,
        phone: request.phone,
        source: request.source || 'website',
      }),
    });
    const body = await res.json();
    if (!res.ok) return { ok: false, error: body?.error || 'Could not start the payment.' };
    order = body as CreatedOrder;
  } catch {
    return { ok: false, error: 'Could not reach the payment server.' };
  }

  return new Promise<PayResult>((resolve) => {
    let settled = false;
    const finish = (result: PayResult) => {
      if (settled) return;
      settled = true;
      resolve(result);
    };

    const checkout = new window.Razorpay!({
      key: order.key_id,
      order_id: order.rzp_order_id,
      amount: order.amount_paise,
      currency: 'INR',
      name: 'SMARTAI',
      description: order.label,
      prefill: { name: request.name, email: request.email, contact: request.phone },
      theme: { color: '#2563eb' },
      modal: {
        ondismiss: () => finish({ ok: false, cancelled: true, error: 'Payment window closed before paying.', orderRef: order.order_ref }),
      },
      handler: (response) => {
        // The browser's word is not enough: the server verifies and fetches the payment.
        fetch('/api/payments/razorpay/verify', {
          method: 'POST',
          headers: headers(request.societyId),
          body: JSON.stringify({
            order_ref: order.order_ref,
            razorpay_payment_id: response.razorpay_payment_id,
            razorpay_signature: response.razorpay_signature,
          }),
        })
          .then(async (res) => {
            const body = await res.json();
            if (!res.ok || !body?.success) {
              finish({ ok: false, error: body?.error || 'The payment could not be confirmed.', orderRef: order.order_ref });
              return;
            }
            finish({
              ok: true,
              orderRef: order.order_ref,
              paymentId: response.razorpay_payment_id,
              receiptNo: body.receipt_no ?? null,
              amountInr: order.amount_inr,
            });
          })
          .catch(() => finish({ ok: false, error: 'Network problem while confirming the payment.', orderRef: order.order_ref }));
      },
    });

    checkout.on('payment.failed', (response) => {
      finish({ ok: false, error: response?.error?.description || 'The payment failed at Razorpay.', orderRef: order.order_ref });
    });

    checkout.open();
  });
}

/** Whether Razorpay is configured, so a page can hide a pay button it cannot honour. */
export async function razorpayReady(societyId?: string): Promise<boolean> {
  try {
    const res = await fetch(`/api/payments/razorpay/status${societyId ? `?society_id=${encodeURIComponent(societyId)}` : ''}`, {
      headers: headers(societyId),
    });
    if (!res.ok) return false;
    const body = await res.json();
    return Boolean(body?.platform?.configured || body?.society?.configured);
  } catch {
    return false;
  }
}
