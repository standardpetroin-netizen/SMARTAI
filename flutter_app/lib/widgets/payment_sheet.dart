import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:qr_flutter/qr_flutter.dart';
import 'package:url_launcher/url_launcher.dart';

import '../services/api_service.dart';
import '../theme.dart';
import 'kit.dart';

/// Paying a bill, and the paid invoice that comes back.
///
/// OWNER 17 Dec: "maintence will be paid to society so give a system to society admin to add
/// bank details or upi bar code ... it will generate bill for them real time, i mean paid
/// invoice in app and on website". The money never touches us: the society's own UPI id is
/// turned into a QR for the exact amount, and the moment the resident confirms, the server
/// mints a numbered receipt that both the app and the website can open again.

const billIcons = <String, IconData>{
  'maintenance': Icons.apartment_rounded,
  'electricity': Icons.bolt_rounded,
  'water': Icons.water_drop_rounded,
  'gas': Icons.local_fire_department_rounded,
  'housing_tax': Icons.account_balance_rounded,
  'fastag': Icons.directions_car_rounded,
  'challan': Icons.gavel_rounded,
};

const billColors = <String, Color>{
  'maintenance': AppColors.cyan,
  'electricity': AppColors.amber,
  'water': Color(0xFF38BDF8),
  'gas': Color(0xFFFB7185),
  'housing_tax': AppColors.emerald,
  'fastag': Color(0xFFA78BFA),
  'challan': Color(0xFFF97316),
};

IconData billIcon(String type) => billIcons[type] ?? Icons.receipt_long_rounded;
Color billColor(String type) => billColors[type] ?? AppColors.cyan;

/// Downloads the paid invoice as a PDF. On the web the browser saves it, on Android
/// the system downloader takes over, so the same link works everywhere.
Future<void> downloadInvoice(BuildContext context, {String receiptNo = '', String billId = ''}) async {
  final url = Api.invoiceUrl(receiptNo: receiptNo, billId: billId);
  try {
    final opened = await launchUrl(Uri.parse(url), mode: LaunchMode.externalApplication);
    if (!opened) {
      await Clipboard.setData(ClipboardData(text: url));
      if (context.mounted) toastWarn(context, 'Could not open the downloader. Invoice link copied.');
      return;
    }
    if (context.mounted) toastOk(context, 'Invoice PDF is downloading.');
  } catch (err) {
    if (context.mounted) toastErr(context, 'Download failed: $err');
  }
}

/// Four stops of one payment, drawn as icons joined by arrows.
class PaymentFlowDiagram extends StatelessWidget {
  const PaymentFlowDiagram({super.key, this.compact = false});

  final bool compact;

  @override
  Widget build(BuildContext context) {
    const stops = <(IconData, String)>[
      (Icons.phone_iphone_rounded, 'You'),
      (Icons.qr_code_2_rounded, 'UPI app'),
      (Icons.account_balance_rounded, 'Society'),
      (Icons.receipt_long_rounded, 'Receipt'),
    ];
    return Container(
      padding: EdgeInsets.symmetric(vertical: compact ? 8 : 12, horizontal: 10),
      decoration: BoxDecoration(
        color: AppColors.surfaceHi.withValues(alpha: 0.55),
        borderRadius: BorderRadius.circular(AppRadius.md),
        border: Border.all(color: AppColors.line),
      ),
      child: Row(
        children: [
          for (var i = 0; i < stops.length; i++) ...[
            Expanded(
              child: Column(
                children: [
                  Container(
                    width: compact ? 30 : 36,
                    height: compact ? 30 : 36,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      gradient: LinearGradient(
                        colors: [
                          AppColors.cyan.withValues(alpha: 0.28),
                          AppColors.emerald.withValues(alpha: 0.18),
                        ],
                      ),
                      border: Border.all(color: AppColors.cyan.withValues(alpha: 0.45)),
                    ),
                    child: Icon(stops[i].$1, size: compact ? 15 : 18, color: AppColors.cyan),
                  ),
                  const SizedBox(height: 5),
                  Text(
                    stops[i].$2,
                    textAlign: TextAlign.center,
                    style: AppText.bodySmall.copyWith(fontSize: 9.5, color: AppColors.muted, height: 1.1),
                  ),
                ],
              ),
            ),
            if (i != stops.length - 1)
              Icon(Icons.arrow_forward_rounded, size: compact ? 12 : 14, color: AppColors.muted.withValues(alpha: 0.7)),
          ],
        ],
      ),
    );
  }
}

/// The sheet a resident sees after tapping Pay on one bill.
class PayBillSheet extends StatefulWidget {
  const PayBillSheet({super.key, required this.bill, required this.unit, required this.onPaid});

  final Map<String, dynamic> bill;
  final String unit;
  final ValueChanged<Map<String, dynamic>> onPaid;

  @override
  State<PayBillSheet> createState() => _PayBillSheetState();
}

class _PayBillSheetState extends State<PayBillSheet> {
  late Future<Map<String, dynamic>> _upi = Api.billUpi(s(widget.bill, 'id'));
  late Future<Map<String, dynamic>> _account = Api.paymentAccount();
  final _ref = TextEditingController();
  String _method = 'UPI';
  bool _busy = false;
  bool _paying = false;
  String _gatewayError = '';

  @override
  void dispose() {
    _ref.dispose();
    super.dispose();
  }

  Future<void> _confirm() async {
    setState(() => _busy = true);
    try {
      final out = await Api.payBill(s(widget.bill, 'id'), method: _method, paymentRef: _ref.text.trim());
      if (!mounted) return;
      setState(() => _busy = false);
      final receipt = asMap(out['receipt']);
      widget.onPaid(receipt);
      Navigator.of(context).pop();
      await showReceiptSheet(context, receipt.isEmpty ? _fallbackReceipt(out) : receipt);
    } on ApiException catch (e) {
      if (!mounted) return;
      setState(() => _busy = false);
      toastErr(context, e.message);
    }
  }

  /**
   * Razorpay, the way a phone can actually finish it.
   *
   * OWNER 18 Dec 2026: "integrate Razorpay now to whole system from flutter app and site both".
   * The order is created and priced on the server, the checkout page opens in the phone's browser,
   * and the app then asks the server about the order until it is paid. Polling matters because the
   * resident may pay and close the browser without coming back, and the server confirms with
   * Razorpay directly, so the bill is never left pending after the money has left the account.
   */
  Future<void> _payWithRazorpay() async {
    setState(() {
      _paying = true;
      _gatewayError = '';
    });
    try {
      final order = await Api.razorpayOrder(
        purpose: 'bill',
        refId: s(widget.bill, 'id'),
        unit: widget.unit,
      );
      final orderRef = s(order, 'order_ref');
      final url = Api.razorpayCheckoutUrl(orderRef);
      final opened = await launchUrl(Uri.parse(url), mode: LaunchMode.externalApplication);
      if (!opened) {
        setState(() {
          _paying = false;
          _gatewayError = 'Could not open the payment window. Try again, or pay by UPI below.';
        });
        return;
      }
      // Ask for up to two minutes; the resident may take a while on a slow UPI app.
      Map<String, dynamic> status = {};
      for (var i = 0; i < 40; i++) {
        await Future<void>.delayed(const Duration(seconds: 3));
        if (!mounted) return;
        status = await Api.razorpayOrderStatus(orderRef);
        if (s(status, 'status') == 'paid') break;
        if (s(status, 'status') == 'failed') break;
      }
      if (!mounted) return;
      setState(() => _paying = false);
      if (s(status, 'status') == 'paid') {
        final receipt = asMap(status['order']);
        widget.onPaid(receipt);
        Navigator.of(context).pop();
        final ref = s(status, 'receipt_no');
        await showReceiptSheet(context, {
          'receipt_no': ref,
          'bill_label': s(widget.bill, 'label', s(widget.bill, 'bill_type')),
          'amount': numOf(widget.bill, 'amount', 0),
          'unit': widget.unit,
          'method': 'Razorpay',
          'paid_at': DateTime.now().toIso8601String(),
        });
        return;
      }
      setState(() {
        _gatewayError = s(status, 'status') == 'failed'
            ? 'Razorpay reported that the payment failed. Nothing was charged.'
            : 'No payment reached us yet. If money left your account it will show here within a minute.';
      });
    } on ApiException catch (e) {
      if (!mounted) return;
      setState(() {
        _paying = false;
        _gatewayError = e.message;
      });
    }
  }

  Map<String, dynamic> _fallbackReceipt(Map<String, dynamic> out) => {
        'receipt_no': s(out, 'transaction_id', 'PAID'),
        'bill_label': s(widget.bill, 'label', s(widget.bill, 'bill_type')),
        'amount': numOf(widget.bill, 'amount', 0),
        'unit': widget.unit,
        'method': _method,
        'paid_at': DateTime.now().toIso8601String(),
      };

  @override
  Widget build(BuildContext context) {
    final type = s(widget.bill, 'bill_type');
    final label = s(widget.bill, 'label', type);
    final amount = numOf(widget.bill, 'amount', 0);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Container(
              width: 42,
              height: 42,
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(12),
                color: billColor(type).withValues(alpha: 0.16),
                border: Border.all(color: billColor(type).withValues(alpha: 0.45)),
              ),
              child: Icon(billIcon(type), size: 21, color: billColor(type)),
            ),
            const SizedBox(width: 11),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(label, style: AppText.h3.copyWith(fontSize: 15)),
                  Text(
                    '${compactMoney(amount)} · ${widget.unit.isEmpty ? 'your flat' : widget.unit}',
                    style: AppText.bodySmall.copyWith(fontSize: 11.5, color: AppColors.muted),
                  ),
                ],
              ),
            ),
          ],
        ),
        const SizedBox(height: 12),
        AppButton(
          label: _paying ? 'Waiting for Razorpay…' : 'Pay ${compactMoney(amount)} with Razorpay',
          icon: Icons.bolt_rounded,
          expand: true,
          onPressed: _paying ? null : _payWithRazorpay,
        ),
        if (_gatewayError.isNotEmpty) ...[
          const SizedBox(height: 8),
          Text(_gatewayError, style: AppText.bodySmall.copyWith(fontSize: 11.5, color: AppColors.amber)),
        ],
        const SizedBox(height: 6),
        Text(
          'UPI, cards, net banking and wallets. The receipt is minted the moment Razorpay confirms it.',
          style: AppText.bodySmall.copyWith(fontSize: 10.5, color: AppColors.faint),
        ),
        const SizedBox(height: 12),
        const PaymentFlowDiagram(),
        const SizedBox(height: 12),
        FutureBuilder<Map<String, dynamic>>(
          future: _upi,
          builder: (context, snap) {
            if (snap.connectionState == ConnectionState.waiting) {
              return const LinearProgressIndicator(minHeight: 2);
            }
            final upi = asMap(snap.data);
            final intent = s(upi, 'intent');
            final upiId = s(upi, 'upi_id');
            if (intent.isEmpty || upiId.isEmpty) {
              return _bankOnly();
            }
            return Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Center(
                  child: Container(
                    padding: const EdgeInsets.all(10),
                    decoration: BoxDecoration(
                      color: Colors.white,
                      borderRadius: BorderRadius.circular(14),
                      border: Border.all(color: AppColors.line),
                    ),
                    child: QrImageView(
                      data: intent,
                      size: 168,
                      backgroundColor: Colors.white,
                      padding: EdgeInsets.zero,
                      eyeStyle: const QrEyeStyle(eyeShape: QrEyeShape.square, color: Color(0xFF0A0B0E)),
                      dataModuleStyle: const QrDataModuleStyle(
                        dataModuleShape: QrDataModuleShape.square,
                        color: Color(0xFF0A0B0E),
                      ),
                    ),
                  ),
                ),
                const SizedBox(height: 8),
                Center(
                  child: Text(
                    'Scan with any UPI app · amount already filled',
                    style: AppText.bodySmall.copyWith(fontSize: 10.5, color: AppColors.muted),
                  ),
                ),
                const SizedBox(height: 10),
                _copyRow(Icons.alternate_email_rounded, 'UPI id', upiId),
                const SizedBox(height: 6),
                _copyRow(Icons.currency_rupee_rounded, 'Payee', s(upi, 'payee_name', 'Society')),
                const SizedBox(height: 10),
                Row(
                  children: [
                    Expanded(
                      child: GhostButton(
                        label: 'Open UPI app',
                        icon: Icons.open_in_new_rounded,
                        dense: true,
                        expand: true,
                        onPressed: () async {
                          final uri = Uri.parse(intent);
                          if (!await launchUrl(uri, mode: LaunchMode.externalApplication)) {
                            toastWarn(context, 'No UPI app answered. Scan the QR instead.');
                          }
                        },
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: GhostButton(
                        label: 'Copy link',
                        icon: Icons.copy_rounded,
                        dense: true,
                        expand: true,
                        onPressed: () async {
                          await Clipboard.setData(ClipboardData(text: intent));
                          if (context.mounted) toastOk(context, 'UPI link copied.');
                        },
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                _bankDetails(),
              ],
            );
          },
        ),
        const SizedBox(height: 14),
        Text('Payment method', style: AppText.kicker.copyWith(fontSize: 9.5)),
        const SizedBox(height: 6),
        Wrap(
          spacing: 6,
          children: [
            for (final m in const ['UPI', 'Card', 'Netbanking', 'Cash'])
              ChoiceChip(
                label: Text(m, style: AppText.bodySmall.copyWith(fontSize: 11)),
                selected: _method == m,
                onSelected: (_) => setState(() => _method = m),
              ),
          ],
        ),
        const SizedBox(height: 10),
        TextField(
          controller: _ref,
          decoration: const InputDecoration(labelText: 'UPI / transaction reference (optional)'),
        ),
        const SizedBox(height: 14),
        AppButton(
          label: _busy ? 'Recording...' : 'I have paid ${compactMoney(amount)}',
          icon: Icons.verified_rounded,
          expand: true,
          onPressed: _busy ? null : _confirm,
        ),
        const SizedBox(height: 6),
        Text(
          'The receipt is generated the moment you confirm and stays in your app and on the website.',
          style: AppText.bodySmall.copyWith(fontSize: 10.5, color: AppColors.muted, height: 1.45),
        ),
      ],
    );
  }

  Widget _bankOnly() {
    return FutureBuilder<Map<String, dynamic>>(
      future: _account,
      builder: (context, snap) {
        final acc = asMap(snap.data);
        if (s(acc, 'account_no').isEmpty) {
          return Glass(
            padding: const EdgeInsets.all(12),
            child: Row(
              children: [
                const Icon(Icons.info_outline_rounded, size: 18, color: AppColors.amber),
                const SizedBox(width: 9),
                Expanded(
                  child: Text(
                    'The society admin has not added a UPI id or bank account yet. Pay at the office and record it here.',
                    style: AppText.bodySmall.copyWith(fontSize: 11, height: 1.5),
                  ),
                ),
              ],
            ),
          );
        }
        return _bankDetails();
      },
    );
  }

  Widget _bankDetails() {
    return FutureBuilder<Map<String, dynamic>>(
      future: _account,
      builder: (context, snap) {
        final acc = asMap(snap.data);
        final bank = s(acc, 'bank_name');
        final acct = s(acc, 'account_no');
        if (bank.isEmpty && acct.isEmpty) return const SizedBox.shrink();
        return Glass(
          padding: const EdgeInsets.all(12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  const Icon(Icons.account_balance_rounded, size: 15, color: AppColors.emerald),
                  const SizedBox(width: 7),
                  Text('Society account', style: AppText.h3.copyWith(fontSize: 12.5)),
                ],
              ),
              const SizedBox(height: 8),
              if (s(acc, 'payee_name').isNotEmpty) KeyValue(label: 'Payee', value: s(acc, 'payee_name'), mono: false),
              if (bank.isNotEmpty) KeyValue(label: 'Bank', value: bank, mono: false),
              if (acct.isNotEmpty) KeyValue(label: 'A/c', value: acct, mono: true),
              if (s(acc, 'ifsc').isNotEmpty) KeyValue(label: 'IFSC', value: s(acc, 'ifsc'), mono: true),
              if (s(acc, 'note').isNotEmpty)
                Padding(
                  padding: const EdgeInsets.only(top: 6),
                  child: Text(s(acc, 'note'), style: AppText.bodySmall.copyWith(fontSize: 10.5, color: AppColors.muted)),
                ),
            ],
          ),
        );
      },
    );
  }

  Widget _copyRow(IconData icon, String label, String value) {
    return Row(
      children: [
        Icon(icon, size: 14, color: AppColors.cyan),
        const SizedBox(width: 8),
        Text('$label  ', style: AppText.bodySmall.copyWith(fontSize: 10.5, color: AppColors.muted)),
        Expanded(
          child: Text(value, style: AppText.monoStyle.copyWith(fontSize: 12, fontWeight: FontWeight.w700)),
        ),
        InkWell(
          onTap: () async {
            await Clipboard.setData(ClipboardData(text: value));
            if (mounted) toastOk(context, '$label copied.');
          },
          child: const Icon(Icons.copy_rounded, size: 14, color: AppColors.muted),
        ),
      ],
    );
  }
}

/// The paid invoice, the same record the website shows.
Future<void> showReceiptSheet(BuildContext context, Map<String, dynamic> receipt) {
  final type = s(receipt, 'bill_type');
  return showAppSheet<void>(
    context,
    title: 'Paid invoice',
    subtitle: 'Receipt ${s(receipt, 'receipt_no')}',
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Container(
              width: 44,
              height: 44,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: AppColors.emerald.withValues(alpha: 0.16),
                border: Border.all(color: AppColors.emerald.withValues(alpha: 0.5)),
              ),
              child: const Icon(Icons.check_rounded, size: 24, color: AppColors.emerald),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(compactMoney(numOf(receipt, 'amount', 0)), style: AppText.metric.copyWith(fontSize: 24)),
                  Text(
                    s(receipt, 'bill_label', type.isEmpty ? 'Bill' : type),
                    style: AppText.bodySmall.copyWith(fontSize: 11.5, color: AppColors.muted),
                  ),
                ],
              ),
            ),
            Pill('PAID', color: AppColors.emerald, dense: true),
          ],
        ),
        const SizedBox(height: 14),
        KeyValue(label: 'Receipt no', value: s(receipt, 'receipt_no'), mono: true),
        KeyValue(label: 'Flat', value: s(receipt, 'unit'), mono: false),
        if (s(receipt, 'resident_name').isNotEmpty)
          KeyValue(label: 'Resident', value: s(receipt, 'resident_name'), mono: false),
        if (s(receipt, 'provider').isNotEmpty) KeyValue(label: 'Biller', value: s(receipt, 'provider'), mono: false),
        if (s(receipt, 'reference').isNotEmpty)
          KeyValue(label: 'Bill ref', value: s(receipt, 'reference'), mono: true),
        KeyValue(label: 'Method', value: s(receipt, 'method', 'UPI'), mono: false),
        if (s(receipt, 'payment_ref').isNotEmpty)
          KeyValue(label: 'Payment ref', value: s(receipt, 'payment_ref'), mono: true),
        KeyValue(label: 'Paid on', value: _prettyDate(s(receipt, 'paid_at')), mono: false),
        const SizedBox(height: 12),
        const PaymentFlowDiagram(compact: true),
        const SizedBox(height: 14),
        AppButton(
          label: 'Download invoice (PDF)',
          icon: Icons.download_rounded,
          expand: true,
          onPressed: () => downloadInvoice(
            context,
            receiptNo: s(receipt, 'receipt_no'),
            billId: s(receipt, 'bill_id'),
          ),
        ),
        const SizedBox(height: 8),
        GhostButton(
          label: 'Copy receipt number',
          icon: Icons.copy_rounded,
          dense: true,
          expand: true,
          onPressed: () async {
            await Clipboard.setData(ClipboardData(text: s(receipt, 'receipt_no')));
            if (context.mounted) toastOk(context, 'Receipt number copied.');
          },
        ),
      ],
    ),
  );
}

String _prettyDate(String iso) {
  if (iso.isEmpty) return '—';
  final parsed = DateTime.tryParse(iso);
  if (parsed == null) return iso;
  final local = parsed.toLocal();
  const months = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];
  final hour = local.hour % 12 == 0 ? 12 : local.hour % 12;
  final minute = local.minute.toString().padLeft(2, '0');
  final ampm = local.hour >= 12 ? 'PM' : 'AM';
  return '${local.day} ${months[local.month - 1]} ${local.year}, $hour:$minute $ampm';
}
