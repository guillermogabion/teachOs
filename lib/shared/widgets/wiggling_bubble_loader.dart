import 'dart:math' as math;
import 'package:flutter/material.dart';

class WigglingBubbleLoader extends StatefulWidget {
  final Color color;
  final double size;

  const WigglingBubbleLoader({
    super.key,
    this.color = const Color(0xFF2563EB), // Matches your _AppTheme.primary
    this.size = 12.0,
  });

  @override
  State<WigglingBubbleLoader> createState() => _WigglingBubbleLoaderState();
}

class _WigglingBubbleLoaderState extends State<WigglingBubbleLoader>
    with SingleTickerProviderStateMixin {
  late AnimationController _controller;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1200),
    )..repeat();
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  Widget _buildBubble(int index) {
    return AnimatedBuilder(
      animation: _controller,
      builder: (context, child) {
        // Stagger the animation timing for each bubble
        final double offset = (index * 0.2);
        final double t = (_controller.value + offset) % 1.0;

        // Use a sine wave to create a smooth, continuous wiggle up and down
        final double y = math.sin(t * math.pi * 2) * (widget.size * 0.4);

        return Transform.translate(offset: Offset(0, y), child: child);
      },
      child: Container(
        margin: EdgeInsets.symmetric(horizontal: widget.size * 0.25),
        width: widget.size,
        height: widget.size,
        decoration: BoxDecoration(
          color: widget.color.withOpacity(
            1.0 - (index * 0.15),
          ), // Slight gradient effect
          shape: BoxShape.circle,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      mainAxisAlignment: MainAxisAlignment.center,
      children: List.generate(3, (index) => _buildBubble(index)),
    );
  }
}
