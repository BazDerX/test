import 'package:flutter/material.dart';

import '../theme/app_theme.dart';
import 'sanaa_panels.dart';

class SanaaBottomNavigation extends StatelessWidget {
  const SanaaBottomNavigation({
    super.key,
    required this.selected,
    required this.onSelected,
    this.highlightSelection = false,
  });
  final bool highlightSelection;
  final int selected;
  final ValueChanged<int> onSelected;
  static const labels = [
    'Нүүр',
    'Тавилга',
    'Тохижуулах',
    'Миний төсөл',
    'Профайл',
  ];
  static const icons = [
    Icons.home_outlined,
    Icons.chair_outlined,
    Icons.crop_free,
    Icons.folder_outlined,
    Icons.person_outline,
  ];
  @override
  Widget build(BuildContext context) => Material(
    color: Colors.white,
    child: SafeArea(
      top: false,
      child: DecoratedBox(
        decoration: BoxDecoration(
          border: highlightSelection
              ? const Border(top: BorderSide(color: AppTheme.border))
              : null,
        ),
        child: Row(
          children: List.generate(
            5,
            (i) => Expanded(
              child: InkWell(
                onTap: () => onSelected(i),
                child: Padding(
                  padding: EdgeInsets.symmetric(
                    vertical: highlightSelection ? 14 : 12,
                  ),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      if (highlightSelection)
                        Container(
                          width: 50,
                          height: 32,
                          decoration: BoxDecoration(
                            color: i == selected ? SanaaPanel.mint : null,
                            borderRadius: BorderRadius.circular(18),
                          ),
                          child: Icon(
                            icons[i],
                            size: 21,
                            color: i == selected
                                ? AppTheme.green
                                : SanaaPanel.secondary,
                          ),
                        )
                      else
                        Icon(
                          icons[i],
                          size: 23,
                          color: i == selected
                              ? AppTheme.green
                              : AppTheme.muted,
                        ),
                      const SizedBox(height: 5),
                      if (highlightSelection)
                        FittedBox(
                          fit: BoxFit.scaleDown,
                          child: Text(
                            labels[i],
                            maxLines: 1,
                            style: TextStyle(
                              fontSize: 10,
                              fontWeight: i == selected
                                  ? FontWeight.w700
                                  : null,
                              color: i == selected
                                  ? AppTheme.green
                                  : AppTheme.muted,
                            ),
                          ),
                        )
                      else ...[
                        Text(
                          labels[i],
                          maxLines: 1,
                          style: TextStyle(
                            fontSize: 9,
                            color: i == selected
                                ? AppTheme.green
                                : AppTheme.muted,
                          ),
                        ),
                        const SizedBox(height: 4),
                        Container(
                          width: 16,
                          height: 3,
                          decoration: BoxDecoration(
                            color: i == selected
                                ? AppTheme.green
                                : Colors.transparent,
                            borderRadius: BorderRadius.circular(4),
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    ),
  );
}
