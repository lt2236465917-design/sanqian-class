import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';

import '../../../Resources/CourseCardBackground.dart';

/// Each visible card owns its shader uniforms. Programs can be shared with
/// the static swatches, and a style change starts a fresh animation.
class CourseCardSurface extends StatefulWidget {
  final CourseCardBackground background;

  CourseCardSurface(this.background) : super(key: ValueKey(background));

  @override
  State<CourseCardSurface> createState() => _CourseCardSurfaceState();
}

class _CourseCardSurfaceState extends State<CourseCardSurface>
    with SingleTickerProviderStateMixin {
  static final _programs = <CourseCardBackground, Future<ui.FragmentProgram>>{};
  late final AnimationController _phase;
  ui.FragmentShader? _shader;
  bool _animate = false;

  @override
  void initState() {
    super.initState();
    _phase = AnimationController(
      vsync: this,
      duration: Duration(seconds: widget.background.seconds),
    );
    _load();
  }

  Future<void> _load() async {
    try {
      final style = widget.background;
      final program = await _programs.putIfAbsent(
        style,
        () => ui.FragmentProgram.fromAsset(
          'shaders/timetable_${style.name}.frag',
        ),
      );
      if (!mounted) return;
      setState(() => _shader = program.fragmentShader());
      _updateMotion();
    } catch (error) {
      debugPrint('Course background unavailable: $error');
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    // Non-interactive renderers still draw the first frame without a loop.
    _animate =
        WidgetsBinding.instance is WidgetsFlutterBinding &&
        TickerMode.of(context) &&
        !MediaQuery.disableAnimationsOf(context) &&
        !MediaQuery.accessibleNavigationOf(context);
    _updateMotion();
  }

  void _updateMotion() {
    if (_shader == null) return;
    if (!_animate) {
      _phase.stop();
    } else if (!_phase.isAnimating) {
      _phase.repeat();
    }
  }

  @override
  void dispose() {
    _phase.dispose();
    _shader?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    final shader = _shader;
    if (shader == null) {
      return ColoredBox(
        color: Color(
          widget.background.tint,
        ).withValues(alpha: dark ? .15 : .26),
      );
    }
    return RepaintBoundary(
      child: CustomPaint(
        painter: _SurfacePainter(shader, _phase, dark),
        willChange: _animate,
      ),
    );
  }
}

class _SurfacePainter extends CustomPainter {
  final ui.FragmentShader shader;
  final Animation<double> phase;
  final bool dark;

  _SurfacePainter(this.shader, this.phase, this.dark) : super(repaint: phase);

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty) return;
    shader
      ..setFloat(0, size.width)
      ..setFloat(1, size.height)
      ..setFloat(2, phase.value * 2 * math.pi)
      ..setFloat(3, dark ? 1 : 0);
    canvas.drawRect(Offset.zero & size, Paint()..shader = shader);
  }

  @override
  bool shouldRepaint(_SurfacePainter oldDelegate) =>
      shader != oldDelegate.shader ||
      dark != oldDelegate.dark ||
      phase != oldDelegate.phase;
}
