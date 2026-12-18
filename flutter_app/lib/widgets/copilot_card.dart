import 'package:flutter/material.dart';

import '../../services/api_service.dart';
import '../../theme.dart';
import '../../widgets/kit.dart';

/// The committee copilot, in the app.
///
/// A committee member standing in the lift does not want a dashboard, they want one answer: kitna
/// collection hua, kaun pending hai, paani kitna bacha hai. The answer comes from the society's own
/// live data, and when the question is not understood the copilot says so instead of inventing a number.
class CopilotCard extends StatefulWidget {
  const CopilotCard({super.key});

  @override
  State<CopilotCard> createState() => _CopilotCardState();
}

class _CopilotCardState extends State<CopilotCard> {
  final _question = TextEditingController();
  bool _asking = false;
  String _answer = '';
  String _intent = '';
  String _confidence = '';
  List<String> _suggestions = const [
    'Is mahine collection kitna hua?',
    'Kaun 60 din se pending hai?',
    'Water tank kitna bhara hai?',
    'Tenant paperwork batao',
  ];

  @override
  void dispose() {
    _question.dispose();
    super.dispose();
  }

  Future<void> _ask([String? preset]) async {
    final text = (preset ?? _question.text).trim();
    if (text.isEmpty || _asking) return;
    setState(() {
      _asking = true;
      _question.text = text;
    });
    try {
      final out = await Api.askCopilot(text);
      setState(() {
        _answer = '${out['answer'] ?? ''}';
        _intent = '${out['intent'] ?? ''}';
        _confidence = '${out['confidence'] ?? ''}';
        final list = asList(out['suggestions']).map((s) => '$s').toList();
        if (list.isNotEmpty) _suggestions = list;
      });
    } catch (err) {
      setState(() => _answer = 'Server se baat nahi ho payi: $err');
    } finally {
      if (mounted) setState(() => _asking = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Glass(
      accent: AppColors.violet,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              const Icon(Icons.auto_awesome_rounded, size: 16, color: AppColors.violet),
              const SizedBox(width: 6),
              Expanded(child: Text('Ask the society', style: AppText.h3.copyWith(fontSize: 14))),
              Pill('Hinglish', color: AppColors.violet),
            ],
          ),
          const SizedBox(height: 2),
          Text('Har jawab society ke live data se aata hai. Samajh na aaye to saaf bolta hai, number nahi banata.',
              style: AppText.bodySmall.copyWith(fontSize: 11)),
          const SizedBox(height: 8),
          Row(
            children: [
              Expanded(
                child: TextField(
                  controller: _question,
                  style: AppText.bodySmall.copyWith(fontSize: 12),
                  onSubmitted: (_) => _ask(),
                  decoration: InputDecoration(
                    hintText: 'Is mahine collection kitna hua?',
                    isDense: true,
                    hintStyle: AppText.bodySmall.copyWith(fontSize: 11, color: AppColors.faint),
                    filled: true,
                    fillColor: AppColors.surfaceHi,
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(10),
                      borderSide: BorderSide.none,
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 8),
              AppButton(
                label: 'Ask',
                icon: Icons.send_rounded,
                dense: true,
                busy: _asking,
                onPressed: _ask,
              ),
            ],
          ),
          const SizedBox(height: 6),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: _suggestions
                .take(4)
                .map(
                  (suggestion) => GestureDetector(
                    onTap: () => _ask(suggestion),
                    child: Container(
                      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(20),
                        border: Border.all(color: AppColors.line),
                      ),
                      child: Text(suggestion, style: AppText.bodySmall.copyWith(fontSize: 10)),
                    ),
                  ),
                )
                .toList(),
          ),
          if (_answer.isNotEmpty) ...[
            const SizedBox(height: 10),
            Container(
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                color: AppColors.inkSoft,
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: AppColors.lineSoft),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    '${_intent.replaceAll('_', ' ')} · confidence $_confidence',
                    style: AppText.bodySmall.copyWith(fontSize: 9, color: AppColors.faint),
                  ),
                  const SizedBox(height: 4),
                  Text(_answer, style: AppText.bodySmall.copyWith(fontSize: 12, height: 1.45)),
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }
}
