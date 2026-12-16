import 'package:flutter/material.dart';

import '../services/session.dart';

/// Clears the unlocked colony and returns to the colony gate.
Future<void> switchColony(BuildContext context) async {
  await ColonySession.clear();
  if (context.mounted) {
    Navigator.of(context).pushNamedAndRemoveUntil('/colony', (route) => false);
  }
}
