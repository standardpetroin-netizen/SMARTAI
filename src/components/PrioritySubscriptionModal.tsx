import React, { useState } from 'react';
import {
  X,
  CheckCircle2,
  ShieldCheck,
  Smartphone,
  ArrowRight,
  Building2,
  QrCode,
  Lock,
  Receipt,
  Users,
  Wrench,
  Info,
} from 'lucide-react';
import { QrCodeSvg } from './QrCodeSvg';
import { useSmartAISociety } from '../context/SmartAISocietyContext';
import { INSTALLATION_FEE, PER_USER_MONTHLY, inr } from '../data/hardwarePricing';
import { payWithRazorpay } from '../lib/razorpayCheckout';

interface PrioritySubscriptionModalProps {
  isOpen: boolean;
  onClose: () => void;
  onSuccess?: () => void;
  initialFlats?: number;
}

type PaymentMethod = 'upi' | 'card' | 'netbanking';

export const PrioritySubscriptionModal: React.FC<PrioritySubscriptionModalProps> = ({
  isOpen,
  onClose,
  onSuccess,
  initialFlats = 250,
}) => {
  const { societyConfig, showToast, subscriptionTargetFeature, activatePrioritySubscription } =
    useSmartAISociety();

  const [userCount, setUserCount] = useState<number>(initialFlats);
  const [paymentMethod, setPaymentMethod] = useState<PaymentMethod>('upi');

  // Society contact details
  const [societyName, setSocietyName] = useState<string>(societyConfig.name || '');
  const [adminName, setAdminName] = useState<string>('');
  const [adminEmail, setAdminEmail] = useState<string>('');
  const [adminPhone, setAdminPhone] = useState<string>('');
  const [upiId, setUpiId] = useState<string>('');

  // Checkout states
  const [isProcessing, setIsProcessing] = useState<boolean>(false);
  const [isPaid, setIsPaid] = useState<boolean>(false);
  const [orderReceiptId, setOrderReceiptId] = useState<string>('');

  if (!isOpen) return null;

  const monthly = userCount * PER_USER_MONTHLY;
  const payableNow = INSTALLATION_FEE + monthly;

  /**
   * OWNER 18 Dec 2026: the society pays us on this screen, so this is a real Razorpay charge.
   * The amount is priced again on the server from the resident count, and the subscription only
   * turns on once Razorpay confirms the money.
   */
  const handlePayOnPriority = async (e: React.FormEvent) => {
    e.preventDefault();
    setIsProcessing(true);
    const result = await payWithRazorpay({
      purpose: 'platform_plan',
      flats: userCount,
      societyId: societyConfig.id,
      name: adminName || societyConfig.name,
      email: adminEmail,
      phone: adminPhone,
      source: 'site_plan_checkout',
    });
    setIsProcessing(false);

    if (result.cancelled) {
      showToast('Payment cancelled', 'Nothing was charged. You can start again whenever you are ready.', 'info');
      return;
    }
    if (!result.ok) {
      showToast('Payment not completed', result.error || 'Razorpay did not confirm the payment.', 'alert');
      return;
    }

    setOrderReceiptId(result.orderRef || result.paymentId || '');
    setIsPaid(true);
    activatePrioritySubscription('pro', userCount, result.amountInr || payableNow);
    if (onSuccess) onSuccess();
  };

  return (
    <div className="fixed inset-0 z-50 bg-slate-950/80 backdrop-blur-md flex items-center justify-center p-3 sm:p-6 overflow-y-auto">
      <div className="bg-white border border-slate-200 rounded-3xl max-w-3xl w-full max-h-[94vh] flex flex-col shadow-2xl overflow-hidden relative">
        {/* Top Header */}
        <div className="px-6 py-4 border-b border-slate-200 bg-gradient-to-r from-blue-900 via-indigo-900 to-slate-900 text-white flex items-center justify-between shrink-0">
          <div className="flex items-center gap-3">
            <div className="w-10 h-10 rounded-2xl bg-gradient-to-tr from-cyan-400 to-blue-500 flex items-center justify-center text-slate-950 shadow-md shadow-cyan-400/30">
              <Building2 className="w-5 h-5" />
            </div>
            <div>
              <h2 className="text-base sm:text-lg font-black tracking-tight">Your colony plan</h2>
              <p className="text-xs text-blue-200">
                {subscriptionTargetFeature
                  ? `${subscriptionTargetFeature} runs on the colony plan below.`
                  : `${inr(INSTALLATION_FEE)} one-time installation, then ${inr(PER_USER_MONTHLY)} per resident user per month.`}
              </p>
            </div>
          </div>

          <button
            onClick={onClose}
            className="w-9 h-9 rounded-xl bg-white/10 hover:bg-white/20 text-white flex items-center justify-center transition-colors cursor-pointer"
            aria-label="Close"
          >
            <X className="w-5 h-5" />
          </button>
        </div>

        {/* Modal Body */}
        <div className="p-6 overflow-y-auto space-y-6">
          {!isPaid ? (
            <form onSubmit={handlePayOnPriority} className="space-y-6">
              {/* What this payment is */}
              <div className="p-4 bg-blue-50 border border-blue-200 rounded-2xl flex items-start gap-3">
                <Info className="w-5 h-5 text-blue-600 shrink-0 mt-0.5" />
                <div className="text-xs text-slate-700 leading-relaxed">
                  <p className="font-bold text-slate-900">What you pay today</p>
                  <p className="mt-0.5">
                    The one-time installation fee of <strong>{inr(INSTALLATION_FEE)}</strong> plus the first
                    month of <strong>{inr(PER_USER_MONTHLY)} per resident user</strong>. Hardware (controllers,
                    cameras, biometrics, drones) is quoted separately after the site survey and is not part of
                    this payment.
                  </p>
                </div>
              </div>

              {/* 1. Resident user count */}
              <div className="p-4 bg-slate-50 border border-slate-200 rounded-2xl space-y-3">
                <div className="flex items-center justify-between gap-3">
                  <div>
                    <label className="text-xs font-bold text-slate-800 flex items-center gap-1.5">
                      <Users className="w-3.5 h-3.5 text-blue-600" /> Active resident users
                    </label>
                    <p className="text-[11px] text-slate-500">
                      Residents with an app login. Billing follows this number every month.
                    </p>
                  </div>
                  <div className="px-3 py-1 bg-white border border-slate-300 rounded-xl font-mono font-black text-base text-blue-600 whitespace-nowrap">
                    {userCount.toLocaleString('en-IN')}
                  </div>
                </div>

                <input
                  type="range"
                  min={50}
                  max={3000}
                  step={10}
                  value={userCount}
                  onChange={(e) => setUserCount(Number(e.target.value))}
                  className="w-full accent-blue-600 cursor-pointer"
                  aria-label="Active resident users"
                />

                <div className="flex justify-between text-[10px] text-slate-400 font-mono">
                  <span>50 users</span>
                  <span>1,500 users</span>
                  <span>3,000+ users</span>
                </div>
              </div>

              {/* 2. Society & committee details */}
              <div className="grid grid-cols-1 sm:grid-cols-2 gap-3">
                <div>
                  <label className="text-xs font-semibold text-slate-700 block mb-1">Society name</label>
                  <input
                    type="text"
                    required
                    value={societyName}
                    onChange={(e) => setSocietyName(e.target.value)}
                    className="w-full px-3.5 py-2.5 rounded-xl border border-slate-200 text-xs font-semibold focus:outline-none focus:ring-2 focus:ring-blue-600"
                    placeholder="e.g. Grand Heights RWA"
                  />
                </div>
                <div>
                  <label className="text-xs font-semibold text-slate-700 block mb-1">Authorised signatory</label>
                  <input
                    type="text"
                    required
                    value={adminName}
                    onChange={(e) => setAdminName(e.target.value)}
                    className="w-full px-3.5 py-2.5 rounded-xl border border-slate-200 text-xs font-semibold focus:outline-none focus:ring-2 focus:ring-blue-600"
                    placeholder="e.g. Mr. Anand Verma (President)"
                  />
                </div>
                <div>
                  <label className="text-xs font-semibold text-slate-700 block mb-1">Billing email</label>
                  <input
                    type="email"
                    required
                    value={adminEmail}
                    onChange={(e) => setAdminEmail(e.target.value)}
                    className="w-full px-3.5 py-2.5 rounded-xl border border-slate-200 text-xs font-semibold focus:outline-none focus:ring-2 focus:ring-blue-600"
                    placeholder="president@society.in"
                  />
                </div>
                <div>
                  <label className="text-xs font-semibold text-slate-700 block mb-1">Phone for alerts</label>
                  <input
                    type="tel"
                    required
                    value={adminPhone}
                    onChange={(e) => setAdminPhone(e.target.value)}
                    className="w-full px-3.5 py-2.5 rounded-xl border border-slate-200 text-xs font-semibold focus:outline-none focus:ring-2 focus:ring-blue-600"
                    placeholder="+91 98220 11223"
                  />
                </div>
              </div>

              {/* 3. Payment method */}
              <div>
                <label className="text-xs font-bold uppercase tracking-wider text-slate-700 block mb-2">
                  Payment method
                </label>
                <div className="grid grid-cols-3 gap-2">
                  <button
                    type="button"
                    onClick={() => setPaymentMethod('upi')}
                    className={`p-3 rounded-xl border text-xs font-bold transition-all flex flex-col items-center gap-1.5 cursor-pointer ${
                      paymentMethod === 'upi'
                        ? 'border-blue-600 bg-blue-50 text-blue-900 shadow-xs'
                        : 'border-slate-200 text-slate-600 hover:bg-slate-50'
                    }`}
                  >
                    <QrCode className="w-4 h-4 text-blue-600" />
                    <span>UPI</span>
                  </button>
                  <button
                    type="button"
                    onClick={() => setPaymentMethod('card')}
                    className={`p-3 rounded-xl border text-xs font-bold transition-all flex flex-col items-center gap-1.5 cursor-pointer ${
                      paymentMethod === 'card'
                        ? 'border-blue-600 bg-blue-50 text-blue-900 shadow-xs'
                        : 'border-slate-200 text-slate-600 hover:bg-slate-50'
                    }`}
                  >
                    <Receipt className="w-4 h-4 text-blue-600" />
                    <span>Card</span>
                  </button>
                  <button
                    type="button"
                    onClick={() => setPaymentMethod('netbanking')}
                    className={`p-3 rounded-xl border text-xs font-bold transition-all flex flex-col items-center gap-1.5 cursor-pointer ${
                      paymentMethod === 'netbanking'
                        ? 'border-blue-600 bg-blue-50 text-blue-900 shadow-xs'
                        : 'border-slate-200 text-slate-600 hover:bg-slate-50'
                    }`}
                  >
                    <Building2 className="w-4 h-4 text-blue-600" />
                    <span>Net banking / RTGS</span>
                  </button>
                </div>

                {paymentMethod === 'upi' && (
                  <div className="mt-3 p-3 bg-slate-50 border border-slate-200 rounded-xl flex items-center gap-3">
                    <QrCode className="w-5 h-5 text-indigo-600 shrink-0" />
                    <input
                      type="text"
                      value={upiId}
                      onChange={(e) => setUpiId(e.target.value)}
                      placeholder="Society UPI VPA (e.g. society@okhdfcbank)"
                      className="w-full bg-white px-3 py-1.5 text-xs font-mono rounded-lg border border-slate-200 focus:outline-none focus:ring-1 focus:ring-blue-600"
                    />
                  </div>
                )}
              </div>

              {/* 4. Amount breakdown */}
              <div className="rounded-2xl border border-slate-200 overflow-hidden">
                <div className="px-4 py-3 bg-slate-50 flex items-center justify-between text-xs">
                  <span className="text-slate-600 flex items-center gap-1.5">
                    <Wrench className="w-3.5 h-3.5 text-slate-500" /> One-time installation
                  </span>
                  <span className="font-mono font-bold text-slate-900">{inr(INSTALLATION_FEE)}</span>
                </div>
                <div className="px-4 py-3 bg-white flex items-center justify-between text-xs border-t border-slate-200">
                  <span className="text-slate-600 flex items-center gap-1.5">
                    <Users className="w-3.5 h-3.5 text-slate-500" /> First month ·{' '}
                    {userCount.toLocaleString('en-IN')} users × {inr(PER_USER_MONTHLY)}
                  </span>
                  <span className="font-mono font-bold text-slate-900">{inr(monthly)}</span>
                </div>
                <div className="px-4 py-3 bg-slate-900 text-white flex items-center justify-between">
                  <div>
                    <p className="text-[11px] uppercase tracking-wider text-slate-400 font-semibold">
                      Payable now
                    </p>
                    <p className="text-[10px] text-slate-400 mt-0.5">
                      Then {inr(monthly)} every month from the next cycle
                    </p>
                  </div>
                  <span className="text-2xl font-black font-mono text-cyan-300">{inr(payableNow)}</span>
                </div>
              </div>

              <button
                type="submit"
                disabled={isProcessing}
                className="w-full px-8 py-3.5 bg-blue-600 hover:bg-blue-700 text-white font-black text-sm rounded-xl shadow-lg shadow-blue-600/25 flex items-center justify-center gap-2 cursor-pointer transition-all active:scale-[0.99] disabled:opacity-60"
              >
                {isProcessing ? (
                  <>
                    <div className="w-4 h-4 border-2 border-white border-t-transparent rounded-full animate-spin" />
                    <span>Confirming payment...</span>
                  </>
                ) : (
                  <>
                    <Lock className="w-4 h-4" />
                    <span>Pay {inr(payableNow)} and start onboarding</span>
                    <ArrowRight className="w-4 h-4" />
                  </>
                )}
              </button>
            </form>
          ) : (
            /* Payment Success Screen */
            <div className="py-8 px-4 text-center space-y-6">
              <div className="w-16 h-16 bg-emerald-100 border border-emerald-300 rounded-3xl flex items-center justify-center text-emerald-600 mx-auto shadow-lg shadow-emerald-500/10">
                <CheckCircle2 className="w-10 h-10" />
              </div>

              <div>
                <span className="text-xs font-black uppercase tracking-widest text-emerald-700 bg-emerald-50 px-3 py-1 rounded-full border border-emerald-200">
                  Payment received
                </span>
                <h3 className="text-2xl font-black text-slate-900 mt-2">Your colony is in the queue</h3>
                <p className="text-xs text-slate-600 max-w-md mx-auto mt-1">
                  Our implementation engineer will call {adminPhone || 'you'} within 2 working hours to book the
                  site survey. Hardware is quoted after the survey.
                </p>
              </div>

              {/* Receipt */}
              <div className="bg-slate-50 border border-slate-200 rounded-2xl p-4 max-w-md mx-auto text-left font-mono text-xs space-y-1.5 text-slate-700">
                <div className="flex justify-between border-b border-slate-200 pb-1.5 font-bold text-slate-900">
                  <span>Receipt</span>
                  <span className="text-blue-600">{orderReceiptId}</span>
                </div>
                <div className="flex justify-between pt-1">
                  <span>Society:</span>
                  <span>{societyName}</span>
                </div>
                <div className="flex justify-between">
                  <span>Resident users:</span>
                  <span>{userCount.toLocaleString('en-IN')}</span>
                </div>
                <div className="flex justify-between">
                  <span>Installation (one-time):</span>
                  <span>{inr(INSTALLATION_FEE)}</span>
                </div>
                <div className="flex justify-between">
                  <span>First month:</span>
                  <span>{inr(monthly)}</span>
                </div>
                <div className="flex justify-between">
                  <span>Monthly from next cycle:</span>
                  <span>{inr(monthly)}</span>
                </div>
                <div className="flex justify-between font-bold text-slate-900 border-t border-slate-200 pt-1.5">
                  <span>Total paid:</span>
                  <span>{inr(payableNow)}</span>
                </div>
              </div>

              {/* App install */}
              <div className="p-5 bg-gradient-to-br from-blue-50 to-indigo-50 border border-blue-200 rounded-3xl max-w-md mx-auto space-y-3">
                <div className="flex items-center justify-center gap-2 text-blue-900 font-bold text-sm">
                  <Smartphone className="w-4 h-4 text-blue-600" />
                  <span>Resident app link for your colony</span>
                </div>

                <div className="p-3 bg-white rounded-2xl shadow-xs inline-block">
                  <QrCodeSvg
                    value={`https://${societyConfig.subdomain || 'society'}.smartaisociety.com/app`}
                    size={140}
                    fgColor="#0f172a"
                    centerBadgeText="APP"
                  />
                </div>

                <div className="flex flex-col sm:flex-row gap-2 justify-center pt-1">
                  <button
                    onClick={() => {
                      // Receipt is generated in the browser: no database dump involved.
                      const lines = [
                        'smartaisociety - payment receipt',
                        `Receipt: ${orderReceiptId}`,
                        `Society: ${societyName}`,
                        `Resident users: ${userCount.toLocaleString('en-IN')}`,
                        `Installation (one-time): ${inr(INSTALLATION_FEE)}`,
                        `First month: ${inr(monthly)}`,
                        `Monthly from next cycle: ${inr(monthly)}`,
                        `Total paid: ${inr(payableNow)}`,
                        `Date: ${new Date().toLocaleString('en-IN')}`,
                      ];
                      const blob = new Blob([lines.join('\n')], { type: 'text/plain;charset=utf-8' });
                      const url = URL.createObjectURL(blob);
                      const a = document.createElement('a');
                      a.href = url;
                      a.download = `smartaisociety_receipt_${orderReceiptId}.txt`;
                      a.click();
                      URL.revokeObjectURL(url);
                      showToast('Receipt downloaded', `Receipt saved for ${orderReceiptId}.`, 'success');
                    }}
                    className="px-4 py-2.5 bg-white border border-slate-300 hover:bg-slate-50 rounded-xl text-xs font-bold text-slate-700 flex items-center justify-center gap-1.5 cursor-pointer shadow-xs"
                  >
                    <Receipt className="w-3.5 h-3.5 text-slate-500" />
                    <span>Download receipt</span>
                  </button>

                  <button
                    onClick={() => {
                      onClose();
                      showToast('Opening app', 'Resident app is ready for your colony.', 'info');
                    }}
                    className="px-4 py-2.5 bg-blue-600 hover:bg-blue-700 rounded-xl text-xs font-bold text-white flex items-center justify-center gap-1.5 cursor-pointer shadow-md shadow-blue-600/20"
                  >
                    <Smartphone className="w-3.5 h-3.5" />
                    <span>Open the app</span>
                  </button>
                </div>
              </div>
            </div>
          )}
        </div>

        {/* Footer */}
        <div className="px-6 py-3.5 bg-slate-50 border-t border-slate-200 flex items-center justify-between text-[11px] text-slate-500 shrink-0">
          <div className="flex items-center gap-2">
            <ShieldCheck className="w-3.5 h-3.5 text-emerald-600" />
            <span>Secure payment · GST invoice issued to the society</span>
          </div>
          <span>smartaisociety billing</span>
        </div>
      </div>
    </div>
  );
};
