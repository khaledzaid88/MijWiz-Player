import 'package:flutter/material.dart';

import '../../theme/themes.dart';

/// The tab bar (design D): icons only, with a glowing circle that glides to
/// the chosen tab and a small spring on the chosen icon. Long-press an icon
/// for its name.
class MijNavBar extends StatelessWidget {
  const MijNavBar({super.key, required this.index, required this.onTap});

  final int index;
  final ValueChanged<int> onTap;

  // (inactive, active, name): the active icon is solid in every theme.
  static List<(IconData, IconData, String)> get _items => [
        (MijIcons.homeOff, MijIcons.homeOn, 'الرئيسية'),
        (MijIcons.exploreOff, MijIcons.exploreOn, 'اكتشف'),
        (MijIcons.libraryMusicOff, MijIcons.libraryMusicOn, 'مكتبتك'),
        (MijIcons.studioOff, MijIcons.studioOn, 'استوديو'),
      ];

  static const double height = 56;
  static const double _glow = 44;

  @override
  Widget build(BuildContext context) {
    final t = context.mij;
    return SafeArea(
      top: false,
      child: SizedBox(
        height: height,
        child: LayoutBuilder(builder: (context, c) {
          final items = _items;
          final w = c.maxWidth / items.length;
          return Stack(
            children: [
              AnimatedPositionedDirectional(
                duration: const Duration(milliseconds: 500),
                curve: Curves.easeOutBack,
                start: index * w + (w - _glow) / 2,
                top: (height - _glow) / 2,
                width: _glow,
                height: _glow,
                child: IgnorePointer(
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: t.accent.withValues(alpha: 0.14),
                      boxShadow: [BoxShadow(color: t.accent.withValues(alpha: 0.35), blurRadius: 18)],
                    ),
                  ),
                ),
              ),
              Row(
                children: [
                  for (var i = 0; i < items.length; i++)
                    Expanded(
                      child: Semantics(
                        button: true,
                        selected: i == index,
                        label: items[i].$3,
                        excludeSemantics: true,
                        child: Tooltip(
                          message: items[i].$3,
                          triggerMode: TooltipTriggerMode.longPress,
                          child: InkResponse(
                            onTap: () => onTap(i),
                            radius: 30,
                            highlightShape: BoxShape.circle,
                            child: SizedBox.expand(
                              child: Center(
                                child: AnimatedScale(
                                  scale: i == index ? 1.12 : 1.0,
                                  duration: const Duration(milliseconds: 450),
                                  curve: Curves.easeOutBack,
                                  child: TweenAnimationBuilder<Color?>(
                                    tween: ColorTween(end: i == index ? t.accent : t.muted),
                                    duration: const Duration(milliseconds: 300),
                                    builder: (_, color, __) => Icon(
                                      i == index ? items[i].$2 : items[i].$1,
                                      color: color,
                                      size: 26,
                                    ),
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                ],
              ),
            ],
          );
        }),
      ),
    );
  }
}
