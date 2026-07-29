import 'dart:ui';
import 'package:flutter/material.dart';

class GooeyLoader extends StatefulWidget {
  const GooeyLoader({super.key});

  @override
  State<GooeyLoader> createState() => _GooeyLoaderState();
}

class _GooeyLoaderState extends State<GooeyLoader>
    with SingleTickerProviderStateMixin {
  late AnimationController _controller;
  late Animation<double> _animation;

  @override
  void initState() {
    super.initState();

    // CSS duration is 1s infinite alternate
    _controller = AnimationController(
      vsync: this,
      duration: const Duration(seconds: 1),
    );

    // CSS Keyframe holds from 90% to 100%.
    // We recreate this pause using a CurvedAnimation with an Interval of 0.0 to 0.9.
    _animation = Tween<double>(begin: 0.0, end: 30.0).animate(
      CurvedAnimation(
        parent: _controller,
        curve: const Interval(0.0, 0.9, curve: Curves.easeInOut),
      ),
    );

    // Recreates the "alternate" property in CSS
    _controller.repeat(reverse: true);
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: 120,
      height: 60,
      child: Container(
        color: Colors.white, // CSS background: #fff
        padding: const EdgeInsets.all(10.0),

        // 1. ColorFiltered + Matrix = CSS contrast(10)
        child: ColorFiltered(
          colorFilter: const ColorFilter.matrix([
            1, 0, 0, 0, 0,
            0, 1, 0, 0, 0,
            0, 0, 1, 0, 0,
            0,
            0,
            0,
            20,
            -1000, // Alpha thresholding creates the sharp "melt" effect
          ]),

          // 2. ImageFiltered = CSS filter: blur(5px)
          child: ImageFiltered(
            imageFilter: ImageFilter.blur(sigmaX: 5, sigmaY: 5),
            child: AnimatedBuilder(
              animation: _animation,
              builder: (context, child) {
                return Stack(
                  children: [
                    // Left Circle (CSS :before)
                    Positioned(
                      left: _animation.value,
                      top: 0,
                      bottom: 0,
                      child: _buildCircle(),
                    ),

                    // Right Circle (CSS :after)
                    Positioned(
                      right: _animation.value,
                      top: 0,
                      bottom: 0,
                      child: _buildCircle(),
                    ),
                  ],
                );
              },
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildCircle() {
    return Container(
      width: 40,
      height: 40,
      decoration: const BoxDecoration(
        color: Color(0xFFFF00FF), // CSS background: #ff00ff
        shape: BoxShape.circle,
      ),
    );
  }
}
