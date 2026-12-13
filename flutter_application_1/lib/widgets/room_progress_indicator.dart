import 'package:flutter/material.dart';

import '../models/room_design_project.dart';
import '../theme/app_theme.dart';

class RoomProgressIndicator extends StatelessWidget {
  const RoomProgressIndicator({super.key, this.step = 1, this.workflow});
  final int step;
  final DesignWorkflow? workflow;
  @override
  Widget build(BuildContext context) {
    final stages = switch (workflow) {
      DesignWorkflow.generation => [
        'Өрөө',
        'Хэв маяг',
        'Тайлбар',
        'Боловсруулалт',
        'Үр дүн',
      ],
      DesignWorkflow.furniture => [
        'Өрөө',
        'Арилгах',
        'Бэлтгэсэн өрөө',
        'Байрлуулах',
      ],
      null => ['Өрөөний зураг'],
    };
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: List.generate(
            stages.length,
            (i) => Expanded(
              child: Container(
                height: 3,
                margin: EdgeInsets.only(right: i < stages.length - 1 ? 5 : 0),
                decoration: BoxDecoration(
                  color: i < step ? AppTheme.green : AppTheme.border,
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
            ),
          ),
        ),
        const SizedBox(height: 10),
        Text(
          workflow == null
              ? stages.single
              : 'Алхам $step/${stages.length} · ${stages.join(' → ')}',
          style: const TextStyle(fontSize: 11, color: AppTheme.muted),
        ),
      ],
    );
  }
}
