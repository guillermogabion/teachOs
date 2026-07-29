import 'dart:math' as math;
import 'package:flutter/material.dart';

class BouncingLogoLoader extends StatefulWidget {
  final double size;

  const BouncingLogoLoader({
    super.key,
    this.size = 50.0, // Size of the bouncing logo
  });

  @override
  State<BouncingLogoLoader> createState() => _BouncingLogoLoaderState();
}

class _BouncingLogoLoaderState extends State<BouncingLogoLoader>
    with SingleTickerProviderStateMixin {
  late AnimationController _controller;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      // Decreased duration to 600ms for a snappy, gravity-like bounce
      duration: const Duration(milliseconds: 600),
    )..repeat(); // Repeats endlessly from 0.0 to 1.0
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: _controller,
      // Supplying the image as a child optimizes performance
      child: Image.asset(
        'assets/icon/teachOs_logo_small.png',
        width: widget.size,
        height: widget.size,
      ),
      builder: (context, child) {
        final double t = _controller.value;

        // 1. Sharp Bounce Math
        // math.sin(t * math.pi) creates a perfect arc that starts at 0, peaks at 1, and ends at 0.
        // The negative sign moves it UP (-y) in Flutter's coordinate system.
        final double bounceHeight = 35.0;
        final double y = -math.sin(t * math.pi) * bounceHeight;

        // 2. Flip Rotation
        // Rotates 180 degrees (pi) per bounce so it constantly flips end-over-end
        final double rotationAngle = t * math.pi;

        // 3. Optional Squish Effect on Impact
        // Shrinks slightly vertically and expands horizontally when hitting the ground (t near 0 or 1)
        final double squish =
            1.0 - math.max(0.0, 0.2 * math.cos(t * math.pi * 2));
        final double stretch =
            1.0 + math.max(0.0, 0.2 * math.cos(t * math.pi * 2));

        return SizedBox(
          width: widget.size + 20,
          // Give enough height for the logo + the peak of the bounce
          height: widget.size + bounceHeight + 10,
          child: Align(
            alignment: Alignment
                .bottomCenter, // Aligns to bottom so it bounces 'off the floor'
            child: Transform.translate(
              offset: Offset(0, y),
              child: Transform.rotate(
                angle: rotationAngle,
                alignment: Alignment.center,
                child: Transform.scale(
                  scaleX: stretch,
                  scaleY: squish,
                  child: child,
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}
