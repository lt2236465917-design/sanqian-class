import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../../Models/PersonalSchedule.dart';
import '../../../Resources/DesignTokens.dart';
import '../../../Utils/SavedCourseFacts.dart';
import 'ScheduleStatusBadge.dart';

/// The same course uses the same accent across the agenda and both grids.
/// Keep red for errors and schedule conflicts.
Color courseAccent(ColorScheme scheme, CourseOccurrence item) {
  final dark = scheme.brightness == Brightness.dark;
  final seed =
      item.course.courseId ??
      (item.course.name ?? '').runes.fold<int>(
        0,
        (hash, code) => hash * 31 + code,
      );
  final palette = dark
      ? const [
          0xFFD9C6FF,
          0xFF8BDED0,
          0xFFFFC69A,
          0xFFABCCFF,
          0xFFE6BDD6,
          0xFFBBD796,
        ]
      : const [
          0xFF5F4087,
          0xFF16635C,
          0xFF874716,
          0xFF335B90,
          0xFF844566,
          0xFF466429,
        ];
  return Color(palette[seed.abs() % palette.length]);
}

String courseTimeLabel(
  String? period,
  String? clock, {
  String separator = '  ',
}) {
  if (period == clock && clock != null) return clock;
  if (period == null || period == '时间待定') return clock ?? '时间待定';
  return "$period$separator${clock ?? '具体时间待定'}";
}

class ScheduleCourseCard extends StatelessWidget {
  final CourseOccurrence item;
  final DateTime now;
  final bool featured;
  final String? dateLabel;
  final bool conflict;
  final VoidCallback onTap;

  const ScheduleCourseCard({
    super.key,
    required this.item,
    required this.now,
    required this.onTap,
    this.featured = false,
    this.dateLabel,
    this.conflict = false,
  });

  String _remaining(DateTime boundary) {
    final minutes = (boundary.difference(now).inMilliseconds / 60000).ceil();
    if (minutes < 60) return '$minutes 分钟';
    final remainder = minutes % 60;
    return '${minutes ~/ 60} 小时${remainder == 0 ? '' : ' $remainder 分钟'}';
  }

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final facts = SavedCourseFacts.fromCourse(item.course);
    final active = item.isOngoing(now);
    final ended = item.end?.isAfter(now) == false;
    final accent = courseAccent(colors, item);
    final ink = colors.onSurface;
    final muted = colors.onSurfaceVariant;
    final time = courseTimeLabel(item.period, item.clockRange);
    final status = active
        ? '正在上课'
        : featured
        ? '下一节课'
        : ended
        ? '已结束'
        : null;
    final countdown = featured && dateLabel == null && item.start != null
        ? active
              ? '还有 ${_remaining(item.end!)} 下课'
              : '${_remaining(item.start!)}后上课'
        : null;

    if (featured) {
      final rightMeta =
          countdown ?? (dateLabel != null ? '$dateLabel · $time' : null);
      final progress = active
          ? (now.difference(item.start!).inMilliseconds /
                    item.end!.difference(item.start!).inMilliseconds)
                .clamp(0.0, 1.0)
          : null;
      return _RuiCFeaturedCard(
        status: status!,
        active: active,
        rightMeta: rightMeta,
        title: item.course.name ?? '未命名课程',
        classroom: facts.classroomLabel,
        progress: progress,
        onTap: onTap,
      );
    }

    final card = Card(
      clipBehavior: Clip.antiAlias,
      child: Semantics(
        button: true,
        child: InkWell(
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.all(DesignTokens.spaceLg),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    DecoratedBox(
                      decoration: BoxDecoration(
                        color: accent,
                        borderRadius: BorderRadius.circular(4),
                      ),
                      child: const SizedBox(width: 4, height: 16),
                    ),
                    const SizedBox(width: DesignTokens.spaceSm),
                    Expanded(
                      child: Text(
                        time,
                        style: TextStyle(
                          fontSize: DesignTokens.fontMeta,
                          height: 1.4,
                          color: colors.onSurfaceVariant,
                          fontWeight: FontWeight.w500,
                        ),
                      ),
                    ),
                    if (status != null) ...[
                      const SizedBox(width: DesignTokens.spaceSm),
                      ConstrainedBox(
                        constraints: const BoxConstraints(maxWidth: 116),
                        child: ScheduleStatusBadge(status, emphasized: active),
                      ),
                    ],
                  ],
                ),
                const SizedBox(height: DesignTokens.spaceSm),
                Text(
                  item.course.name ?? '未命名课程',
                  style: TextStyle(
                    fontSize: DesignTokens.fontHeadline,
                    height: 1.4,
                    fontWeight: FontWeight.w600,
                    color: ink,
                  ),
                ),
                const SizedBox(height: DesignTokens.spaceXs),
                _line(Icons.place_outlined, facts.classroomLabel, muted),
                if (facts.teacher != null) ...[
                  const SizedBox(height: DesignTokens.spaceXs),
                  _line(
                    Icons.person_outline_rounded,
                    facts.teacher!,
                    muted,
                    meta: true,
                  ),
                ],
                if (conflict) ...[
                  const SizedBox(height: DesignTokens.spaceSm),
                  _line(
                    Icons.event_busy_outlined,
                    '与其他课程时间重叠',
                    colors.error,
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
    return ended ? Opacity(opacity: 0.65, child: card) : card;
  }

  Widget _line(
    IconData icon,
    String text,
    Color color, {
    bool strong = false,
    bool meta = false,
  }) => Row(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Padding(
        padding: const EdgeInsets.only(top: 2),
        child: Icon(icon, size: 18, color: color),
      ),
      const SizedBox(width: DesignTokens.spaceSm),
      Expanded(
        child: Text(
          text,
          style: TextStyle(
            height: 1.45,
            fontSize: meta ? DesignTokens.fontMeta : DesignTokens.fontBody,
            color: color,
            fontWeight: strong ? FontWeight.w500 : FontWeight.w400,
          ),
        ),
      ),
    ],
  );
}

/// Inspired by RuiC-card-skill: layered pearl foil, ~32° holographic bands,
/// subtle star glints, bright rim, and pointer-driven 3D parallax tilt.
class _RuiCFeaturedCard extends StatefulWidget {
  final String status;
  final bool active;
  final String? rightMeta;
  final String title;
  final String classroom;
  final double? progress;
  final VoidCallback onTap;

  const _RuiCFeaturedCard({
    required this.status,
    required this.active,
    required this.rightMeta,
    required this.title,
    required this.classroom,
    required this.progress,
    required this.onTap,
  });

  @override
  State<_RuiCFeaturedCard> createState() => _RuiCFeaturedCardState();
}

class _RuiCFeaturedCardState extends State<_RuiCFeaturedCard>
    with TickerProviderStateMixin {
  late final AnimationController _flowController;
  late final AnimationController _resetController;
  Offset _pointer = Offset.zero; // normalized [-1, 1]
  Offset _resetFrom = Offset.zero;
  Size _cardSize = Size.zero;
  bool _flowConfigured = false;

  @override
  void initState() {
    super.initState();
    _flowController = AnimationController(
      vsync: this,
      duration: const Duration(seconds: 24),
      value: 0.25,
    );
    _resetController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 360),
    )..addListener(_onResetTick);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final disableMotion = MediaQuery.disableAnimationsOf(context);
    final isRealApp = WidgetsBinding.instance is WidgetsFlutterBinding;
    if (disableMotion || !isRealApp) {
      if (_flowController.isAnimating) {
        _flowController.stop();
      }
      if (!_flowConfigured) {
        _flowController.value = 0.25;
        _flowConfigured = true;
      }
      return;
    }
    if (!_flowController.isAnimating) {
      _flowController.repeat();
    }
    _flowConfigured = true;
  }

  void _onResetTick() {
    final t = Curves.easeOutCubic.transform(_resetController.value);
    setState(() {
      _pointer = Offset.lerp(_resetFrom, Offset.zero, t) ?? Offset.zero;
    });
  }

  void _updatePointer(Offset localPosition) {
    if (_cardSize.isEmpty) return;
    if (_resetController.isAnimating) _resetController.stop();
    final nx = ((localPosition.dx / _cardSize.width) * 2 - 1).clamp(-1.0, 1.0);
    final ny = ((localPosition.dy / _cardSize.height) * 2 - 1).clamp(-1.0, 1.0);
    setState(() => _pointer = Offset(nx, ny));
  }

  void _releasePointer() {
    if (_pointer == Offset.zero) return;
    if (MediaQuery.disableAnimationsOf(context)) {
      setState(() => _pointer = Offset.zero);
      return;
    }
    _resetFrom = _pointer;
    _resetController.forward(from: 0);
  }

  @override
  void dispose() {
    _flowController.dispose();
    _resetController
      ..removeListener(_onResetTick)
      ..dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final dark = colors.brightness == Brightness.dark;
    final disableMotion = MediaQuery.disableAnimationsOf(context);
    final radius = BorderRadius.circular(DesignTokens.radiusMedium);
    final ink = colors.onSurface;
    final muted = colors.onSurfaceVariant;

    // Gentle parallax tilt capped at ~4 degrees.
    final maxRad = disableMotion ? 0.0 : (4.0 * math.pi / 180.0);
    final tiltX = -_pointer.dy * maxRad;
    final tiltY = _pointer.dx * maxRad;
    final transform = Matrix4.identity()
      ..setEntry(3, 2, 0.0012)
      ..rotateX(tiltX)
      ..rotateY(tiltY);

    final baseColor = dark ? const Color(0xFF241B35) : const Color(0xFFEFE6FC);

    return Semantics(
      button: true,
      child: LayoutBuilder(
        builder: (context, constraints) => Listener(
          behavior: HitTestBehavior.translucent,
          onPointerDown: (e) {
            final box = context.findRenderObject() as RenderBox?;
            if (box != null) _cardSize = box.size;
            _updatePointer(e.localPosition);
          },
          onPointerMove: (e) => _updatePointer(e.localPosition),
          onPointerUp: (_) => _releasePointer(),
          onPointerCancel: (_) => _releasePointer(),
          child: AnimatedBuilder(
            animation: _flowController,
            builder: (context, child) {
              return Transform(
                alignment: Alignment.center,
                transform: transform,
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    borderRadius: radius,
                    boxShadow: [
                      BoxShadow(
                        color: colors.primary.withValues(
                          alpha: dark ? .28 : .14,
                        ),
                        blurRadius: 20,
                        offset: Offset(-_pointer.dx * 3, 8 - _pointer.dy * 2),
                      ),
                    ],
                  ),
                  child: ClipRRect(
                    borderRadius: radius,
                    child: Stack(
                      children: [
                        Positioned.fill(
                          child: ColoredBox(color: baseColor),
                        ),
                        Positioned.fill(
                          child: IgnorePointer(
                            child: CustomPaint(
                              painter: _LiquidPurplePainter(
                                dark: dark,
                                pointer: _pointer,
                                phase: _flowController.value * math.pi * 2,
                              ),
                            ),
                          ),
                        ),
                        child!,
                      ],
                    ),
                  ),
                ),
              );
            },
            child: Material(
              color: Colors.transparent,
              borderRadius: radius,
              clipBehavior: Clip.antiAlias,
              child: InkWell(
                borderRadius: radius,
                onTap: widget.onTap,
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: DesignTokens.spaceLg,
                    vertical: 14,
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Row(
                        children: [
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 10,
                              vertical: 4,
                            ),
                            decoration: BoxDecoration(
                              color: colors.surface.withValues(
                                alpha: dark ? .78 : .86,
                              ),
                              borderRadius: BorderRadius.circular(999),
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                if (widget.active) ...[
                                  Container(
                                    width: 6,
                                    height: 6,
                                    decoration: BoxDecoration(
                                      color: colors.primary,
                                      shape: BoxShape.circle,
                                    ),
                                  ),
                                  const SizedBox(width: 6),
                                ],
                                Text(
                                  widget.status,
                                  style: TextStyle(
                                    fontSize: DesignTokens.fontCaption,
                                    fontWeight: FontWeight.w600,
                                    color: colors.primary,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          if (widget.rightMeta != null) ...[
                            const SizedBox(width: DesignTokens.spaceSm),
                            Expanded(
                              child: Text(
                                widget.rightMeta!,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                textAlign: TextAlign.right,
                                style: TextStyle(
                                  fontSize: DesignTokens.fontMeta,
                                  fontWeight: FontWeight.w500,
                                  color: muted,
                                ),
                              ),
                            ),
                          ],
                        ],
                      ),
                      const SizedBox(height: 10),
                      Row(
                        crossAxisAlignment: CrossAxisAlignment.center,
                        children: [
                          Expanded(
                            flex: 3,
                            child: Text(
                              widget.title,
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: DesignTokens.fontTitle,
                                height: 1.3,
                                fontWeight: FontWeight.w700,
                                color: ink,
                              ),
                            ),
                          ),
                          const SizedBox(width: DesignTokens.spaceMd),
                          Flexible(
                            flex: 2,
                            child: Align(
                              alignment: Alignment.centerRight,
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Icon(
                                    Icons.place_outlined,
                                    size: 15,
                                    color: muted,
                                  ),
                                  const SizedBox(width: 3),
                                  Flexible(
                                    child: Text(
                                      widget.classroom,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      textAlign: TextAlign.right,
                                      style: TextStyle(
                                        fontSize: DesignTokens.fontMeta,
                                        fontWeight: FontWeight.w500,
                                        color: muted,
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ],
                      ),
                      if (widget.progress != null) ...[
                        const SizedBox(height: DesignTokens.spaceMd),
                        LinearProgressIndicator(
                          value: widget.progress,
                          semanticsLabel: '本节课进度',
                          color: colors.primary,
                          backgroundColor: colors.primary.withValues(
                            alpha: .15,
                          ),
                          minHeight: 4,
                          borderRadius: BorderRadius.circular(4),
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
    );
  }
}

class _LiquidPurplePainter extends CustomPainter {
  final bool dark;
  final Offset pointer;
  final double phase; // 0..2*pi seamless loop

  const _LiquidPurplePainter({
    required this.dark,
    required this.pointer,
    required this.phase,
  });

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty) return;
    final w = size.width;
    final h = size.height;
    final rect = Offset.zero & size;

    // 1. Five organic purple fluid blobs on coprime harmonic orbits.
    final blobs = dark
        ? const [
            (Color(0xFF7E57C2), 0.50, 0.22, 0.34, 0.26, 0.56, 1, 2, 0.0),
            (Color(0xFF5E45A6), 0.44, 0.78, 0.38, 0.30, 0.62, 2, 1, 1.3),
            (Color(0xFFA678E8), 0.34, 0.52, 0.66, 0.28, 0.54, 3, 2, 2.4),
            (Color(0xFF8A52B8), 0.38, 0.18, 0.72, 0.26, 0.48, 1, 3, 3.7),
            (Color(0xFFE4D4FF), 0.18, 0.68, 0.28, 0.22, 0.44, 2, 3, 4.9),
          ]
        : const [
            (Color(0xFF9D78DB), 0.42, 0.20, 0.32, 0.28, 0.60, 1, 2, 0.0),
            (Color(0xFFC5A3F5), 0.58, 0.76, 0.36, 0.32, 0.68, 2, 1, 1.3),
            (Color(0xFF8F82E8), 0.28, 0.54, 0.68, 0.26, 0.58, 3, 2, 2.4),
            (Color(0xFFC792E3), 0.36, 0.16, 0.76, 0.26, 0.52, 1, 3, 3.7),
            (Color(0xFFFFFFFF), 0.52, 0.64, 0.26, 0.24, 0.48, 2, 3, 4.9),
          ];

    for (final (color, alpha, bx, by, ax, rBase, fx, fy, offset) in blobs) {
      final cx =
          bx +
          math.sin(phase * fx + offset) * ax +
          pointer.dx * (0.08 + offset * 0.01);
      final cy =
          by +
          math.cos(phase * fy + offset * 1.15) * 0.28 +
          pointer.dy * (0.07 + offset * 0.01);
      final breath = 1.0 + 0.14 * math.sin(phase * 2 + offset * 1.7);
      final radius = math.max(w, h) * rBase * breath;
      final center = Offset(cx * w, cy * h);
      final paint = Paint()
        ..shader = RadialGradient(
          colors: [
            color.withValues(alpha: alpha),
            color.withValues(alpha: alpha * 0.35),
            color.withValues(alpha: 0),
          ],
          stops: const [0.0, 0.52, 1.0],
        ).createShader(Rect.fromCircle(center: center, radius: radius));
      canvas.drawRect(rect, paint);
    }

    // 2. Two soft caustic water ribbons drifting across the surface.
    _drawRibbon(
      canvas,
      size,
      yBase: 0.38 + math.sin(phase + 0.6) * 0.12 + pointer.dy * 0.06,
      amp: 0.18,
      freqPhase: phase,
      color: (dark ? const Color(0xFFE4D4FF) : Colors.white).withValues(
        alpha: dark ? 0.12 : 0.36,
      ),
      strokeWidth: h * 0.34,
    );
    _drawRibbon(
      canvas,
      size,
      yBase: 0.68 + math.cos(phase * 2 + 1.4) * 0.10 - pointer.dy * 0.05,
      amp: 0.14,
      freqPhase: -phase * 2 + 2.1,
      color: (dark ? const Color(0xFFB39DDB) : const Color(0xFFE0CCFF))
          .withValues(alpha: dark ? 0.16 : 0.34),
      strokeWidth: h * 0.26,
    );
  }

  void _drawRibbon(
    Canvas canvas,
    Size size, {
    required double yBase,
    required double amp,
    required double freqPhase,
    required Color color,
    required double strokeWidth,
  }) {
    final w = size.width;
    final h = size.height;
    final path = Path()
      ..moveTo(-w * 0.1, h * (yBase + math.sin(freqPhase) * amp))
      ..cubicTo(
        w * 0.25,
        h * (yBase - math.cos(freqPhase + 0.8) * amp),
        w * 0.62,
        h * (yBase + math.sin(freqPhase + 2.1) * amp),
        w * 1.1,
        h * (yBase + math.cos(freqPhase + 3.2) * amp * 0.8),
      );
    final paint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = strokeWidth
      ..strokeCap = StrokeCap.round
      ..color = color
      ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 18);
    canvas.drawPath(path, paint);
  }

  @override
  bool shouldRepaint(covariant _LiquidPurplePainter oldDelegate) =>
      oldDelegate.dark != dark ||
      oldDelegate.pointer != pointer ||
      oldDelegate.phase != phase;
}
