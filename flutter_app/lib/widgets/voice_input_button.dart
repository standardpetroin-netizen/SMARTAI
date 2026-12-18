import 'package:flutter/material.dart';
import 'package:speech_to_text/speech_to_text.dart' as stt;

import '../theme.dart';

/// Voice entry for the people who cannot type: a guard at a barrier, in Hindi.
///
/// OWNER 18 Dec 2026: the audit listed a voice-first guard mode as one of the things that would
/// make the gate usable by a guard who is holding a walkie-talkie, not a keyboard. This widget is
/// deliberately small: it listens in Hindi, drops the recognised words into the field the guard was
/// going to type in, and stops. Nothing is sent anywhere until the guard presses the normal button,
/// so a misheard name can always be corrected before it becomes a gate record.
///
/// Honest limit: recognition is done by the phone's own speech service (Google on Android), so it
/// needs that service installed and a network or on-device Hindi model. If it is unavailable the
/// button says so instead of pretending to listen.
class VoiceInputButton extends StatefulWidget {
  const VoiceInputButton({
    super.key,
    required this.onWords,
    this.label = 'Bolkar likhein',
    this.compact = false,
  });

  final ValueChanged<String> onWords;
  final String label;
  final bool compact;

  @override
  State<VoiceInputButton> createState() => _VoiceInputButtonState();
}

class _VoiceInputButtonState extends State<VoiceInputButton> {
  final stt.SpeechToText _speech = stt.SpeechToText();
  bool _listening = false;
  String _heard = '';
  String? _problem;

  @override
  void dispose() {
    _speech.cancel();
    super.dispose();
  }

  Future<void> _toggle() async {
    if (_listening) {
      await _speech.stop();
      if (mounted) setState(() => _listening = false);
      return;
    }
    setState(() {
      _problem = null;
      _heard = '';
    });
    final available = await _speech.initialize(
      onError: (error) {
        if (!mounted) return;
        setState(() {
          _listening = false;
          _problem = error.errorMsg.replaceAll('_', ' ');
        });
      },
      onStatus: (status) {
        if (!mounted) return;
        if (status == 'done' || status == 'notListening') setState(() => _listening = false);
      },
    );
    if (!available) {
      if (mounted) {
        setState(() => _problem = 'Is phone me Hindi speech service nahi mili.');
      }
      return;
    }
    setState(() => _listening = true);
    await _speech.listen(
      localeId: 'hi_IN',
      listenFor: const Duration(seconds: 12),
      pauseFor: const Duration(seconds: 3),
      onResult: (result) {
        if (!mounted) return;
        setState(() => _heard = result.recognizedWords);
        if (result.finalResult && result.recognizedWords.trim().isNotEmpty) {
          widget.onWords(result.recognizedWords.trim());
          setState(() => _listening = false);
        }
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final colour = _listening ? AppColors.red : AppColors.cyan;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        GestureDetector(
          onTap: _toggle,
          child: Container(
            padding: EdgeInsets.symmetric(horizontal: widget.compact ? 10 : 12, vertical: widget.compact ? 6 : 8),
            decoration: BoxDecoration(
              color: colour.withValues(alpha: 0.12),
              borderRadius: BorderRadius.circular(10),
              border: Border.all(color: colour.withValues(alpha: 0.45)),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(_listening ? Icons.stop_circle_outlined : Icons.mic_rounded, size: 15, color: colour),
                const SizedBox(width: 6),
                Text(
                  _listening ? 'Sun raha hoon…' : widget.label,
                  style: AppText.bodySmall.copyWith(color: colour, fontWeight: FontWeight.w700, fontSize: 11),
                ),
              ],
            ),
          ),
        ),
        if (_heard.isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(top: 4),
            child: Text('Suna: $_heard', style: AppText.bodySmall.copyWith(fontSize: 10.5)),
          ),
        if (_problem != null)
          Padding(
            padding: const EdgeInsets.only(top: 4),
            child: Text(_problem!, style: AppText.bodySmall.copyWith(fontSize: 10.5, color: AppColors.amber)),
          ),
      ],
    );
  }
}
