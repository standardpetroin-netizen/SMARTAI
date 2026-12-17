import React, { useMemo, useState } from 'react';
import {
  ArrowRight,
  Banknote,
  Building2,
  Car,
  CheckCircle2,
  Cpu,
  Droplet,
  Flame,
  Gavel,
  HardDrive,
  Minus,
  Plus,
  QrCode,
  Radio,
  ReceiptText,
  ShieldCheck,
  Smartphone,
  Users,
  Wrench,
  Zap,
} from 'lucide-react';
import {
  HARDWARE_GROUPS,
  HARDWARE_ITEMS,
  INSTALLATION_FEE,
  PER_USER_MONTHLY,
  inr,
} from '../data/hardwarePricing';

interface ServicesPricingProps {
  onStartProvisioningWithConfig: (flats: number, isWhiteLabel: boolean) => void;
  onOpenPriorityCheckout?: () => void;
  onOpenLeadModal?: () => void;
}

const SERVICES = [
  {
    icon: Smartphone,
    name: 'Resident mobile app',
    line: 'Every flat gets the app on Android and iOS.',
    inside: [
      'Maintenance bill with UPI, card and netbanking payment',
      'Visitor OTP pass with QR, courier pre-approval',
      'Complaints with SLA clock and photo proof of closure',
      'Notices, amenity booking and payment receipts',
    ],
  },
  {
    icon: ShieldCheck,
    name: 'Gate security terminal',
    line: 'The guard cabin stops using registers.',
    inside: [
      'Visitor entry with photo, OTP and flat confirmation',
      'Biometric guard patrol rounds with missed-round alarm',
      'Delivery and staff passes, inside headcount live',
      'Forced-entry SOS straight to the committee',
    ],
  },
  {
    icon: Radio,
    name: 'Autonomous drone command',
    line: 'Drone flies on its own when something is wrong.',
    inside: [
      'Manual sortie by the society admin, any time',
      'Auto dispatch when a CCTV is tampered, covered or moved',
      'Thermal and zoom feed, strobe and siren on approach',
      'Every sortie logged with flight path and stills',
    ],
  },
  {
    icon: Droplet,
    name: 'Automated water operations',
    line: 'Tanks and pumps run without a phone call.',
    inside: [
      'Live litres in every tank, overflow siren',
      'Dry-run protection and motor auto cut-off',
      'Pump on/off from the app, with audit trail',
      'Daily consumption and pump-hour reports',
    ],
  },
  {
    icon: Building2,
    name: 'Society admin panel',
    line: 'The committee stops chasing Excel sheets.',
    inside: [
      'Collection health, defaulters and dues notice desk',
      'Flats, residents, staff and shift roster in one place',
      'Helpdesk SLAs, notices and circular broadcast',
      'Security, water and drone dashboards',
    ],
  },
  {
    icon: Cpu,
    name: 'Device fabric (IoT)',
    line: 'Your colony keeps the hardware stack it already trusts.',
    inside: [
      'Water, biometric, CCTV, gate, meter, drone and gateway devices',
      'Pick the company first, then only the model number and IP',
      'Protocols handled: Modbus TCP, MQTT, RTSP, ONVIF, ISAPI, MAVLink',
      'Only the colony admin can operate a device, everyone sees results',
    ],
  },
];

const BILL_KINDS = [
  { name: 'Maintenance', note: 'Monthly society charge per flat', icon: Building2, tone: 'bg-blue-50 text-blue-600' },
  { name: 'Housing tax', note: 'Municipal property tax', icon: ReceiptText, tone: 'bg-emerald-50 text-emerald-600' },
  { name: 'Electricity', note: 'MPPKVVCL / DISCOM bill', icon: Zap, tone: 'bg-amber-50 text-amber-600' },
  { name: 'Water', note: 'Water utility and tanker surcharge', icon: Droplet, tone: 'bg-sky-50 text-sky-600' },
  { name: 'Gas', note: 'Piped gas and cylinder refill', icon: Flame, tone: 'bg-rose-50 text-rose-600' },
  { name: 'FASTag', note: 'Toll tag top-up', icon: Car, tone: 'bg-violet-50 text-violet-600' },
  { name: 'Challan', note: 'Traffic and parking challan', icon: Gavel, tone: 'bg-orange-50 text-orange-600' },
];

const PAY_STEPS = [
  { label: 'Resident taps a bill', note: 'In the app', icon: Smartphone },
  { label: 'Society QR opens', note: 'Amount pre-filled', icon: QrCode },
  { label: 'UPI or bank pays', note: 'Society account', icon: Banknote },
  { label: 'Paid invoice', note: 'App + website', icon: ReceiptText },
];

const STEPS = [
  {
    title: 'Site survey',
    body: 'We walk the pump room, gate, lobbies and CCTV layout and confirm what your colony already has.',
  },
  {
    title: 'Installation',
    body: 'Hardware is mounted, wired and commissioned, then every device is paired to your colony account.',
  },
  {
    title: 'Setup and training',
    body: 'Flats, staff and guards are onboarded. Committee and guard cabin get hands-on training.',
  },
  {
    title: 'Go live',
    body: 'Residents download the app, billing starts, and you get a named engineer on call.',
  },
];

const INCLUDED_IN_INSTALL = [
  'Colony account, domain and branding setup',
  'Device pairing, protocol configuration and commissioning',
  'Installation labour, cabling termination and testing',
  'Resident, guard and committee onboarding with training',
  'Data migration from your current billing sheet',
  'Support during the first 30 days after go-live',
];

export const ServicesPricing: React.FC<ServicesPricingProps> = ({
  onStartProvisioningWithConfig,
  onOpenPriorityCheckout,
  onOpenLeadModal,
}) => {
  const [users, setUsers] = useState<number>(250);
  const [qty, setQty] = useState<Record<string, number>>(() =>
    Object.fromEntries(HARDWARE_ITEMS.map((item) => [item.id, item.defaultQty])),
  );

  const monthly = users * PER_USER_MONTHLY;
  const firstYear = INSTALLATION_FEE + monthly * 12;

  const hardwareLines = useMemo(
    () =>
      HARDWARE_ITEMS.filter((item) => (qty[item.id] || 0) > 0).map((item) => ({
        item,
        units: qty[item.id] || 0,
        total: (qty[item.id] || 0) * item.price,
      })),
    [qty],
  );

  const hardwareTotal = hardwareLines.reduce((sum, line) => sum + line.total, 0);
  const hardwareUnits = hardwareLines.reduce((sum, line) => sum + line.units, 0);

  const step = (id: string, delta: number) => {
    setQty((prev) => {
      const next = Math.max(0, Math.min(99, (prev[id] || 0) + delta));
      return { ...prev, [id]: next };
    });
  };

  const setPreset = (preset: 'reset' | 'clear' | 'cctv') => {
    if (preset === 'reset') {
      setQty(Object.fromEntries(HARDWARE_ITEMS.map((item) => [item.id, item.defaultQty])));
      return;
    }
    if (preset === 'clear') {
      setQty(Object.fromEntries(HARDWARE_ITEMS.map((item) => [item.id, 0])));
      return;
    }
    setQty(
      Object.fromEntries(
        HARDWARE_ITEMS.map((item) => [item.id, item.group === 'CCTV' ? item.defaultQty : 0]),
      ),
    );
  };

  return (
    <>
      {/* ---------------- Services ---------------- */}
      <section id="services" className="py-20 px-6 bg-white border-b border-slate-200">
        <div className="max-w-6xl mx-auto">
          <div className="max-w-3xl">
            <span className="inline-flex items-center gap-2 px-3 py-1 rounded-full bg-blue-50 border border-blue-200 text-blue-700 text-[11px] font-black uppercase tracking-wider">
              What your society gets
            </span>
            <h2 className="text-3xl sm:text-5xl font-black text-slate-900 tracking-tight mt-4">
              One platform for the{' '}
              <span className="bg-gradient-to-r from-blue-600 via-indigo-600 to-cyan-500 bg-clip-text text-transparent">
                whole society
              </span>
            </h2>
            <p className="text-slate-600 mt-3 text-base leading-relaxed">
              Residents, guard cabin, committee and the site team work from the same records. Nothing is
              re-typed between a register, a WhatsApp group and an Excel sheet. Below is exactly what is
              switched on for a colony, in the order it usually gets used.
            </p>
          </div>

          <div className="grid grid-cols-1 md:grid-cols-2 lg:grid-cols-3 gap-5 mt-10">
            {SERVICES.map((service) => (
              <div
                key={service.name}
                className="p-6 rounded-3xl bg-slate-50 border border-slate-200 hover:border-blue-300 hover:bg-white hover:shadow-lg hover:shadow-slate-200/60 transition-all"
              >
                <div className="w-11 h-11 rounded-2xl bg-blue-600 text-white flex items-center justify-center shadow-md shadow-blue-600/25">
                  <service.icon className="w-5 h-5" />
                </div>
                <h3 className="text-base font-black text-slate-900 mt-4">{service.name}</h3>
                <p className="text-sm text-slate-600 mt-1">{service.line}</p>
                <ul className="mt-4 space-y-2">
                  {service.inside.map((point) => (
                    <li key={point} className="flex gap-2 text-xs text-slate-600 leading-relaxed">
                      <CheckCircle2 className="w-3.5 h-3.5 text-emerald-600 shrink-0 mt-0.5" />
                      <span>{point}</span>
                    </li>
                  ))}
                </ul>
              </div>
            ))}
          </div>

          {/* What a resident pays, and where the money lands */}
          <div className="mt-12 rounded-3xl border border-slate-200 bg-gradient-to-br from-slate-50 via-white to-blue-50/60 p-7">
            <div className="flex flex-wrap items-start justify-between gap-4">
              <div className="max-w-2xl">
                <span className="inline-flex items-center gap-2 px-3 py-1 rounded-full bg-emerald-50 border border-emerald-200 text-emerald-700 text-[11px] font-black uppercase tracking-wider">
                  <Banknote className="w-3.5 h-3.5" /> Money collected in the app
                </span>
                <h3 className="text-2xl sm:text-3xl font-black text-slate-900 tracking-tight mt-3">
                  Everything a flat owes, paid from the same app
                </h3>
                <p className="text-sm text-slate-600 mt-2 leading-relaxed">
                  The committee adds its own bank account and UPI id once. A resident taps the bill, scans
                  the society QR with any UPI app, and the paid invoice with a receipt number is generated
                  in that same second, in the app and on the website, ready to download as a PDF. Money
                  reaches the society account directly, never through us.
                </p>
              </div>
              <div className="flex items-center gap-2 rounded-2xl border border-slate-200 bg-white px-4 py-3">
                <ReceiptText className="w-5 h-5 text-emerald-600" />
                <div>
                  <p className="text-[10px] font-black uppercase tracking-wider text-slate-500">On every payment</p>
                  <p className="text-sm font-black text-slate-900">Numbered receipt, PDF download</p>
                </div>
              </div>
            </div>

            <div className="grid grid-cols-2 md:grid-cols-4 lg:grid-cols-7 gap-3 mt-6">
              {BILL_KINDS.map((bill) => (
                <div
                  key={bill.name}
                  className="rounded-2xl border border-slate-200 bg-white p-3 hover:border-blue-300 hover:shadow-md transition-all"
                >
                  <div className={`w-9 h-9 rounded-xl flex items-center justify-center ${bill.tone}`}>
                    <bill.icon className="w-4 h-4" />
                  </div>
                  <p className="text-xs font-black text-slate-900 mt-2 leading-tight">{bill.name}</p>
                  <p className="text-[10px] text-slate-500 mt-1 leading-snug">{bill.note}</p>
                </div>
              ))}
            </div>

            <div className="mt-6 grid grid-cols-1 md:grid-cols-[1fr_auto] gap-4 items-center rounded-2xl border border-slate-200 bg-white p-4">
              <div className="flex items-center gap-2 sm:gap-4 flex-wrap">
                {PAY_STEPS.map((step, index) => (
                  <React.Fragment key={step.label}>
                    <div className="flex items-center gap-2">
                      <div className="w-9 h-9 rounded-full bg-slate-900 text-cyan-300 flex items-center justify-center">
                        <step.icon className="w-4 h-4" />
                      </div>
                      <div>
                        <p className="text-[11px] font-black text-slate-900 leading-none">{step.label}</p>
                        <p className="text-[10px] text-slate-500 leading-tight mt-1">{step.note}</p>
                      </div>
                    </div>
                    {index !== PAY_STEPS.length - 1 && (
                      <ArrowRight className="w-4 h-4 text-slate-300 hidden sm:block" />
                    )}
                  </React.Fragment>
                ))}
              </div>
              <div className="flex items-center gap-2 justify-start md:justify-end">
                <QrCode className="w-5 h-5 text-blue-600" />
                <p className="text-[11px] font-semibold text-slate-600 max-w-[220px] leading-snug">
                  One QR per bill, with the exact amount already filled in.
                </p>
              </div>
            </div>
          </div>

          {/* Onboarding steps + what the one-time fee covers */}
          <div className="grid grid-cols-1 lg:grid-cols-2 gap-6 mt-12">
            <div className="p-7 rounded-3xl bg-slate-900 text-white">
              <h3 className="text-lg font-black tracking-tight flex items-center gap-2">
                <Wrench className="w-4 h-4 text-cyan-400" /> How onboarding runs
              </h3>
              <p className="text-xs text-slate-400 mt-1">Two to three weeks from survey to go-live, per colony.</p>
              <ol className="mt-5 space-y-4">
                {STEPS.map((item, index) => (
                  <li key={item.title} className="flex gap-3">
                    <span className="w-7 h-7 rounded-xl bg-white/10 border border-white/15 text-cyan-300 font-mono font-bold text-xs flex items-center justify-center shrink-0">
                      {index + 1}
                    </span>
                    <div>
                      <p className="text-sm font-bold text-white">{item.title}</p>
                      <p className="text-xs text-slate-400 leading-relaxed mt-0.5">{item.body}</p>
                    </div>
                  </li>
                ))}
              </ol>
            </div>

            <div className="p-7 rounded-3xl bg-blue-50 border border-blue-200">
              <h3 className="text-lg font-black tracking-tight text-slate-900">
                What the one-time installation fee covers
              </h3>
              <p className="text-xs text-slate-600 mt-1">
                Billed once, when your colony goes live. It is not a deposit and it is not repeated.
              </p>
              <ul className="mt-5 space-y-2.5">
                {INCLUDED_IN_INSTALL.map((point) => (
                  <li key={point} className="flex gap-2 text-xs text-slate-700 leading-relaxed">
                    <CheckCircle2 className="w-4 h-4 text-blue-600 shrink-0" />
                    <span>{point}</span>
                  </li>
                ))}
              </ul>
              <p className="text-[11px] text-slate-500 mt-4 leading-relaxed">
                Hardware (controllers, cameras, biometrics, drones) is a separate purchase and is priced
                in the sheet below.
              </p>
            </div>
          </div>
        </div>
      </section>

      {/* ---------------- Pricing ---------------- */}
      <section id="pricing" className="py-20 px-6 bg-slate-50 border-b border-slate-200">
        <div className="max-w-6xl mx-auto">
          <div className="max-w-3xl">
            <span className="inline-flex items-center gap-2 px-3 py-1 rounded-full bg-emerald-50 border border-emerald-200 text-emerald-800 text-[11px] font-black uppercase tracking-wider">
              Pricing, in plain numbers
            </span>
            <h2 className="text-3xl sm:text-5xl font-black text-slate-900 tracking-tight mt-4">
              ₹1,00,000 once. Then ₹200 per resident per month.
            </h2>
            <p className="text-slate-600 mt-3 text-base leading-relaxed">
              One installation fee when the colony goes live, then a flat ₹200 per active resident user each
              month. Hardware is separate. No per-flat tiering, no annual lock-in, no hidden add-ons.
            </p>
          </div>

          <div className="grid grid-cols-1 md:grid-cols-3 gap-4 mt-8">
            <div className="p-6 rounded-3xl bg-white border-2 border-slate-900 shadow-lg shadow-slate-200/60">
              <p className="text-[11px] font-black uppercase tracking-wider text-slate-500">
                One-time installation
              </p>
              <p className="text-3xl font-black text-slate-900 font-mono mt-2">{inr(INSTALLATION_FEE)}</p>
              <p className="text-xs text-slate-500 mt-2 leading-relaxed">
                Survey, setup, installation labour, device commissioning, training and 30-day handholding.
              </p>
            </div>
            <div className="p-6 rounded-3xl bg-white border-2 border-blue-600 shadow-lg shadow-blue-600/10 relative">
              <span className="absolute -top-2.5 left-6 bg-blue-600 text-white text-[10px] font-black uppercase px-2.5 py-0.5 rounded-full">
                Monthly
              </span>
              <p className="text-[11px] font-black uppercase tracking-wider text-slate-500">
                Per resident user
              </p>
              <p className="text-3xl font-black text-blue-700 font-mono mt-2">
                {inr(PER_USER_MONTHLY)}
                <span className="text-sm font-bold text-slate-500 font-sans"> / user / month</span>
              </p>
              <p className="text-xs text-slate-500 mt-2 leading-relaxed">
                Only for residents who actually use the app. Billing drops when a user is removed.
              </p>
            </div>
            <div className="p-6 rounded-3xl bg-white border border-slate-200 shadow-xs">
              <p className="text-[11px] font-black uppercase tracking-wider text-slate-500">Hardware</p>
              <p className="text-3xl font-black text-slate-900 font-mono mt-2">Separate</p>
              <p className="text-xs text-slate-500 mt-2 leading-relaxed">
                Priced per unit below. Buy only what your colony needs, from the brands you already use.
              </p>
            </div>
          </div>

          {/* User count -> monthly */}
          <div className="mt-8 p-6 sm:p-8 rounded-3xl bg-white border border-slate-200 shadow-sm">
            <div className="flex flex-col sm:flex-row sm:items-end sm:justify-between gap-4">
              <div>
                <label className="text-sm font-bold text-slate-900 flex items-center gap-2">
                  <Users className="w-4 h-4 text-blue-600" /> Active resident users in your colony
                </label>
                <p className="text-xs text-slate-500 mt-1">
                  Usually close to the number of occupied flats. Move the slider to see your monthly bill.
                </p>
              </div>
              <div className="px-4 py-2 bg-slate-900 text-white rounded-2xl font-mono font-black text-lg">
                {users.toLocaleString('en-IN')} users
              </div>
            </div>

            <input
              type="range"
              min={50}
              max={3000}
              step={10}
              value={users}
              onChange={(event) => setUsers(Number(event.target.value))}
              className="w-full mt-5 accent-blue-600 cursor-pointer"
              aria-label="Active resident users"
            />
            <div className="flex justify-between text-[11px] text-slate-400 font-mono mt-2">
              <span>50</span>
              <span>500</span>
              <span>1,500</span>
              <span>3,000+</span>
            </div>

            <div className="grid grid-cols-1 sm:grid-cols-3 gap-4 mt-6 pt-6 border-t border-slate-200">
              <div>
                <p className="text-[11px] uppercase font-black tracking-wider text-slate-500">Monthly</p>
                <p className="text-2xl font-black text-blue-700 font-mono mt-1">{inr(monthly)}</p>
                <p className="text-[11px] text-slate-500 mt-1">
                  {users.toLocaleString('en-IN')} × {inr(PER_USER_MONTHLY)}
                </p>
              </div>
              <div>
                <p className="text-[11px] uppercase font-black tracking-wider text-slate-500">One-time</p>
                <p className="text-2xl font-black text-slate-900 font-mono mt-1">{inr(INSTALLATION_FEE)}</p>
                <p className="text-[11px] text-slate-500 mt-1">Paid once at go-live</p>
              </div>
              <div>
                <p className="text-[11px] uppercase font-black tracking-wider text-slate-500">First year</p>
                <p className="text-2xl font-black text-emerald-700 font-mono mt-1">{inr(firstYear)}</p>
                <p className="text-[11px] text-slate-500 mt-1">Installation + 12 months</p>
              </div>
            </div>
          </div>

          {/* Hardware builder */}
          <div className="mt-10">
            <div className="flex flex-col sm:flex-row sm:items-end sm:justify-between gap-3">
              <div>
                <h3 className="text-2xl font-black text-slate-900 tracking-tight flex items-center gap-2">
                  <HardDrive className="w-5 h-5 text-blue-600" /> Hardware sheet
                </h3>
                <p className="text-xs text-slate-500 mt-1">
                  Quantities start at a typical 250-flat society. Change them to match your site; the total
                  updates instantly.
                </p>
              </div>
              <div className="flex items-center gap-2">
                <button
                  type="button"
                  onClick={() => setPreset('reset')}
                  className="px-3 py-1.5 text-xs font-bold rounded-xl bg-white border border-slate-300 text-slate-700 hover:border-blue-400 hover:text-blue-700 transition-colors cursor-pointer"
                >
                  Typical 250-flat set
                </button>
                <button
                  type="button"
                  onClick={() => setPreset('cctv')}
                  className="px-3 py-1.5 text-xs font-bold rounded-xl bg-white border border-slate-300 text-slate-700 hover:border-blue-400 hover:text-blue-700 transition-colors cursor-pointer"
                >
                  CCTV only
                </button>
                <button
                  type="button"
                  onClick={() => setPreset('clear')}
                  className="px-3 py-1.5 text-xs font-bold rounded-xl bg-white border border-slate-300 text-slate-700 hover:border-rose-400 hover:text-rose-600 transition-colors cursor-pointer"
                >
                  Clear
                </button>
              </div>
            </div>

            <div className="mt-5 rounded-3xl border border-slate-200 bg-white overflow-hidden">
              {HARDWARE_GROUPS.map((group) => {
                const items = HARDWARE_ITEMS.filter((item) => item.group === group);
                return (
                  <div key={group}>
                    <div className="px-5 py-2.5 bg-slate-100 border-y border-slate-200 text-[11px] font-black uppercase tracking-wider text-slate-600">
                      {group}
                    </div>
                    {items.map((item) => {
                      const units = qty[item.id] || 0;
                      return (
                        <div
                          key={item.id}
                          className={`px-5 py-4 flex flex-col sm:flex-row sm:items-center gap-3 border-b border-slate-100 last:border-b-0 ${
                            units > 0 ? 'bg-white' : 'bg-slate-50/60'
                          }`}
                        >
                          <div className="flex-1 min-w-0">
                            <p className="text-sm font-bold text-slate-900">
                              {item.name}
                              <span className="ml-2 text-[11px] font-semibold text-blue-700 bg-blue-50 border border-blue-200 px-1.5 py-0.5 rounded-md">
                                {item.brand}
                              </span>
                            </p>
                            <p className="text-[11px] text-slate-500 mt-0.5">{item.spec}</p>
                          </div>

                          <div className="flex items-center gap-4 sm:gap-6">
                            <div className="text-right">
                              <p className="text-sm font-black text-slate-900 font-mono">{inr(item.price)}</p>
                              <p className="text-[10px] text-slate-400">per {item.unit}</p>
                            </div>

                            <div className="flex items-center gap-1.5">
                              <button
                                type="button"
                                onClick={() => step(item.id, -1)}
                                className="w-7 h-7 rounded-lg border border-slate-300 bg-white text-slate-700 hover:border-blue-400 hover:text-blue-700 flex items-center justify-center cursor-pointer transition-colors"
                                aria-label={`Reduce ${item.name}`}
                              >
                                <Minus className="w-3.5 h-3.5" />
                              </button>
                              <span className="w-9 text-center font-mono font-black text-sm text-slate-900">
                                {units}
                              </span>
                              <button
                                type="button"
                                onClick={() => step(item.id, 1)}
                                className="w-7 h-7 rounded-lg border border-slate-300 bg-white text-slate-700 hover:border-blue-400 hover:text-blue-700 flex items-center justify-center cursor-pointer transition-colors"
                                aria-label={`Add ${item.name}`}
                              >
                                <Plus className="w-3.5 h-3.5" />
                              </button>
                            </div>

                            <div className="w-24 text-right">
                              <p className={`text-sm font-black font-mono ${units > 0 ? 'text-slate-900' : 'text-slate-300'}`}>
                                {inr(units * item.price)}
                              </p>
                            </div>
                          </div>
                        </div>
                      );
                    })}
                  </div>
                );
              })}

              <div className="px-5 py-4 bg-slate-900 text-white flex flex-col sm:flex-row sm:items-center sm:justify-between gap-2">
                <div className="text-xs text-slate-300">
                  {hardwareUnits} unit{hardwareUnits === 1 ? '' : 's'} selected ·{' '}
                  {hardwareLines.length} line item{hardwareLines.length === 1 ? '' : 's'}
                </div>
                <div className="flex items-baseline gap-2">
                  <span className="text-[11px] uppercase font-black tracking-wider text-slate-400">
                    Hardware total
                  </span>
                  <span className="text-2xl font-black font-mono text-cyan-300">{inr(hardwareTotal)}</span>
                </div>
              </div>
            </div>
          </div>

          {/* Grand summary + CTAs */}
          <div className="mt-8 p-6 sm:p-8 rounded-3xl bg-white border-2 border-slate-900 shadow-xl shadow-slate-200/60">
            <div className="grid grid-cols-1 sm:grid-cols-3 gap-6">
              <div>
                <p className="text-[11px] uppercase font-black tracking-wider text-slate-500">
                  One-time, at go-live
                </p>
                <p className="text-2xl font-black text-slate-900 font-mono mt-1">
                  {inr(INSTALLATION_FEE + hardwareTotal)}
                </p>
                <p className="text-[11px] text-slate-500 mt-1">
                  Installation {inr(INSTALLATION_FEE)} + hardware {inr(hardwareTotal)}
                </p>
              </div>
              <div>
                <p className="text-[11px] uppercase font-black tracking-wider text-slate-500">Every month</p>
                <p className="text-2xl font-black text-blue-700 font-mono mt-1">{inr(monthly)}</p>
                <p className="text-[11px] text-slate-500 mt-1">
                  {users.toLocaleString('en-IN')} resident users
                </p>
              </div>
              <div>
                <p className="text-[11px] uppercase font-black tracking-wider text-slate-500">
                  Total first year
                </p>
                <p className="text-2xl font-black text-emerald-700 font-mono mt-1">
                  {inr(INSTALLATION_FEE + hardwareTotal + monthly * 12)}
                </p>
                <p className="text-[11px] text-slate-500 mt-1">Hardware, installation and 12 months</p>
              </div>
            </div>

            <div className="mt-6 pt-6 border-t border-slate-200 flex flex-col sm:flex-row gap-3">
              {onOpenLeadModal && (
                <button
                  type="button"
                  onClick={onOpenLeadModal}
                  className="flex-1 px-6 py-4 bg-blue-600 hover:bg-blue-700 text-white font-black rounded-2xl shadow-lg shadow-blue-600/25 transition-all flex items-center justify-center gap-2 cursor-pointer active:scale-[0.98]"
                >
                  Book a site survey for this configuration
                  <ArrowRight className="w-4 h-4" />
                </button>
              )}
              {onOpenPriorityCheckout && (
                <button
                  type="button"
                  onClick={onOpenPriorityCheckout}
                  className="px-6 py-4 bg-slate-900 hover:bg-slate-800 text-white font-bold rounded-2xl transition-all flex items-center justify-center gap-2 cursor-pointer active:scale-[0.98]"
                >
                  Confirm plan and pay
                </button>
              )}
              <button
                type="button"
                onClick={() => onStartProvisioningWithConfig(users, true)}
                className="px-6 py-4 bg-white border border-slate-300 hover:border-blue-400 hover:text-blue-700 text-slate-800 font-bold rounded-2xl transition-all flex items-center justify-center gap-2 cursor-pointer active:scale-[0.98]"
              >
                Start onboarding
              </button>
            </div>
            <p className="text-[11px] text-slate-500 mt-3">
              Prices are per colony and exclude GST. Hardware is quoted once and stays yours; the monthly fee
              covers the software, hosting and support.
            </p>
          </div>
        </div>
      </section>
    </>
  );
};
