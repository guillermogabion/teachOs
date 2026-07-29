import 'package:flutter/material.dart';

class TeachOsSlidingLoader extends StatefulWidget {
  const TeachOsSlidingLoader({super.key});

  @override
  State<TeachOsSlidingLoader> createState() => _TeachOsSlidingLoaderState();
}

class _TeachOsSlidingLoaderState extends State<TeachOsSlidingLoader>
    with SingleTickerProviderStateMixin {
  late AnimationController _controller;
  late Animation<double> _animation;

  @override
  void initState() {
    super.initState();

    // 1s infinite alternate duration from the CSS
    _controller = AnimationController(
      vsync: this,
      duration: const Duration(seconds: 1),
    );

    // Recreates the CSS keyframe timing (90% to 100% pause)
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
      width: 120, // CSS width
      height: 60, // CSS height
      // No background color here = completely transparent background
      child: AnimatedBuilder(
        animation: _animation,
        // Supplying the image as a child for better performance
        child: SizedBox(
          width: 40, // CSS circle width
          height: 40,
          child: Image.asset(
            'assets/icon/teachOs_logo_small.png',
            fit: BoxFit.contain,
          ),
        ),
        builder: (context, child) {
          return Stack(
            children: [
              // Left Logo (Moves Right)
              Positioned(
                // 10px base padding + animation value
                left: 10 + _animation.value,
                top: 10,
                child: child!,
              ),

              // Right Logo (Moves Left)
              Positioned(
                // 10px base padding + animation value
                right: 10 + _animation.value,
                top: 10,
                child: child,
              ),
            ],
          );
        },
      ),
    );
  }
}
