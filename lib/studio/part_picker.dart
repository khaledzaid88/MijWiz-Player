import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../theme/mij_icons.dart';
import '../theme/themes.dart';

String clockOf(num s) {
  final v = s.round();
  return '${v ~/ 60}:${(v % 60).toString().padLeft(2, '0')}';
}

/// Where the loudest [dur] seconds of the song start, from its waveform —
/// usually the chorus. Skips the first few seconds of intro.
int loudestStart(List<double>? wave, int songLen, int dur) {
  final fallback = ((songLen - dur) / 3).round().clamp(0, math.max(0, songLen - dur)).toInt();
  if (wave == null || wave.length < 8 || songLen <= dur) return fallback;
  final n = wave.length;
  final win = (dur / songLen * n).round().clamp(1, n);
  final skip = (n * .06).round();
  var sum = 0.0;
  for (var i = skip; i < skip + win && i < n; i++) {
    sum += wave[i];
  }
  var best = sum, bestAt = skip;
  for (var i = skip + 1; i + win <= n; i++) {
    sum += wave[i + win - 1] - wave[i - 1];
    if (sum > best) {
      best = sum;
      bestAt = i;
    }
  }
  return (bestAt / n * songLen).round().clamp(0, songLen - dur);
}

/// The part of the song a video uses: its range written left to right with a
/// play button, then the song's waveform with the part on it. Drag the part to
/// move it, or its edges to make it longer or shorter. While it plays, a line
/// shows where the sound is inside the part.
class PartPicker extends StatefulWidget {
  const PartPicker({
    super.key,
    required this.wave,
    required this.songLen,
    required this.start,
    required this.dur,
    required this.onChanged,
    this.maxDur = 180,
    this.minDur = 5,
    this.loading = false,
    this.playing = false,
    this.fetching = false,
    this.position,
    this.onPlay,
    this.onDragEnd,
    this.fixedLength = false,
  });

  final List<double>? wave;
  final int songLen;
  final int start;
  final int dur;
  final int maxDur, minDur;
  final void Function(int start, int dur) onChanged;
  final bool loading;
  final bool playing;
  final bool fetching;

  /// Seconds played inside the part (0 = its start), while playing.
  final Stream<Duration>? position;
  final VoidCallback? onPlay;
  final VoidCallback? onDragEnd;

  /// Only move the part; its length is set elsewhere.
  final bool fixedLength;

  @override
  State<PartPicker> createState() => _PartPickerState();
}

class _PartPickerState extends State<PartPicker> {
  int? _mode; // 0 move, 1 start edge, 2 end edge
  double _grabX = 0;
  int _grabS = 0, _grabD = 0;

  static final List<double> _fake = () {
    final r = math.Random(11);
    return List.generate(60, (_) => (8 + r.nextInt(27)) / 35);
  }();

  @override
  Widget build(BuildContext context) {
    final t = context.mij;
    final len = widget.songLen;
    final s = widget.start, d = widget.dur;
    final wave = widget.wave ?? _fake;
    final a = s / len, b = (s + d) / len;
    final lenText = d < 60 ? '$d ث' : (d % 60 == 0 ? '${d ~/ 60} د' : '${clockOf(d)} د');
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      // Range and play button, written left to right like a timeline.
      Directionality(
        textDirection: TextDirection.ltr,
        child: Row(children: [
          if (widget.onPlay != null)
            SizedBox(
              width: 40,
              height: 40,
              child: IconButton.filled(
                padding: EdgeInsets.zero,
                style: IconButton.styleFrom(backgroundColor: t.accent, foregroundColor: t.onAccent),
                tooltip: widget.playing ? 'إيقاف' : 'استمع إلى المقطع',
                onPressed: widget.fetching ? null : widget.onPlay,
                icon: widget.fetching
                    ? SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2, color: t.onAccent))
                    : Icon(widget.playing ? MijIcons.pause : MijIcons.playArrow, size: 22),
              ),
            ),
          const SizedBox(width: 10),
          Text('${clockOf(s)}  →  ${clockOf(s + d)}',
              style: TextStyle(fontSize: 15, fontWeight: FontWeight.w800, color: t.accent, fontFeatures: const [
                FontFeature.tabularFigures(),
              ])),
          const SizedBox(width: 8),
          Directionality(
            textDirection: TextDirection.rtl,
            child: Text('($lenText)', style: TextStyle(color: t.muted, fontSize: 13)),
          ),
          const Spacer(),
          if (widget.playing && widget.position != null)
            StreamBuilder<Duration>(
              stream: widget.position,
              builder: (_, p) => Text(clockOf(s + (p.data?.inMilliseconds ?? 0) / 1000),
                  style: TextStyle(color: t.text, fontWeight: FontWeight.w700, fontSize: 13)),
            ),
        ]),
      ),
      const SizedBox(height: 8),
      Directionality(
        textDirection: TextDirection.ltr,
        child: SizedBox(
          height: 84,
          child: LayoutBuilder(builder: (context, c) {
            final w = c.maxWidth;
            return GestureDetector(
              behavior: HitTestBehavior.opaque,
              onHorizontalDragStart: (e) {
                final x = e.localPosition.dx;
                final l = w * a, r = w * b;
                _mode = widget.fixedLength
                    ? 0
                    : (x - l).abs() < 22
                        ? 1
                        : ((x - r).abs() < 22 ? 2 : (x > l && x < r ? 0 : null));
                var ns = s;
                if (_mode == null || (widget.fixedLength && (x < l || x > r))) {
                  // Outside the part: jump the part there.
                  ns = ((x / w) * len - d / 2).round().clamp(0, len - d);
                  widget.onChanged(ns, d);
                  _mode = 0;
                }
                _grabX = x;
                _grabS = ns;
                _grabD = d;
              },
              onHorizontalDragUpdate: (e) {
                final ds = ((e.localPosition.dx - _grabX) / w * len).round();
                if (_mode == 0) {
                  widget.onChanged((_grabS + ds).clamp(0, len - _grabD), _grabD);
                } else if (_mode == 1) {
                  final ns = (_grabS + ds).clamp(0, _grabS + _grabD - widget.minDur);
                  final nd = (_grabD + _grabS - ns).clamp(widget.minDur, widget.maxDur);
                  widget.onChanged(_grabS + _grabD - nd, nd);
                } else if (_mode == 2) {
                  widget.onChanged(_grabS, (_grabD + ds).clamp(widget.minDur, math.min(widget.maxDur, len - _grabS)));
                }
              },
              onHorizontalDragEnd: (_) => widget.onDragEnd?.call(),
              child: Stack(children: [
                Positioned.fill(
                  child: Container(
                    decoration: BoxDecoration(color: t.surface, borderRadius: BorderRadius.circular(10)),
                    padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 8),
                    child: Row(children: [
                      for (var i = 0; i < wave.length; i++)
                        Expanded(
                          child: Center(
                            child: FractionallySizedBox(
                              heightFactor: (0.12 + 0.88 * wave[i]).clamp(0.12, 1.0),
                              child: Container(
                                margin: const EdgeInsets.symmetric(horizontal: .6),
                                decoration: BoxDecoration(
                                  borderRadius: BorderRadius.circular(1),
                                  color: ((i + .5) / wave.length >= a && (i + .5) / wave.length <= b)
                                      ? t.accent
                                      : t.muted.withValues(alpha: .35),
                                ),
                              ),
                            ),
                          ),
                        ),
                    ]),
                  ),
                ),
                Positioned(
                  left: w * a,
                  width: math.max(10, w * (b - a)),
                  top: 0,
                  bottom: 0,
                  child: IgnorePointer(
                    child: Container(
                      decoration: BoxDecoration(
                        border: Border.all(color: t.accent, width: 2.5),
                        borderRadius: BorderRadius.circular(8),
                        color: t.accent.withValues(alpha: .10),
                      ),
                      child: widget.fixedLength
                          ? null
                          : Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
                              Container(width: 6, margin: const EdgeInsets.symmetric(vertical: 24), color: t.accent),
                              Container(width: 6, margin: const EdgeInsets.symmetric(vertical: 24), color: t.accent),
                            ]),
                    ),
                  ),
                ),
                // Where the sound is, while listening.
                if (widget.playing && widget.position != null)
                  StreamBuilder<Duration>(
                    stream: widget.position,
                    builder: (_, p) {
                      final at = (s + (p.data?.inMilliseconds ?? 0) / 1000).clamp(s.toDouble(), (s + d).toDouble());
                      return Positioned(
                        left: w * at / len - 1.5,
                        top: 0,
                        bottom: 0,
                        child: IgnorePointer(
                          child: Container(
                            width: 3,
                            decoration: BoxDecoration(
                              color: t.text,
                              borderRadius: BorderRadius.circular(2),
                              boxShadow: const [BoxShadow(color: Colors.black54, blurRadius: 4)],
                            ),
                          ),
                        ),
                      );
                    },
                  ),
                if (widget.loading)
                  const Positioned(
                    right: 8,
                    top: 6,
                    child: SizedBox(width: 14, height: 14, child: CircularProgressIndicator(strokeWidth: 2)),
                  ),
              ]),
            );
          }),
        ),
      ),
    ]);
  }
}
