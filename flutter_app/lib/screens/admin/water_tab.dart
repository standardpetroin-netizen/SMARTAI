import 'package:flutter/material.dart';

import '../../services/api_service.dart';
import '../society_admin_screen.dart';
import '../water_ops_screen.dart';

class WaterTab extends StatelessWidget {
  const WaterTab({super.key, required this.data, required this.onChanged});

  final AdminData data;
  final VoidCallback onChanged;

  @override
  Widget build(BuildContext context) {
    final water = WaterData(tanks: data.tanks, pumps: data.pumps, audit: data.audit);
    return WaterOpsBody(data: water, onChanged: onChanged);
  }
}
