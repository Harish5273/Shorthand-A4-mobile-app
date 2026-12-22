import 'package:flutter/material.dart';

/// Zero-dependency animated skeleton shimmer for offline OCR & A4 processing.
class SkeletonShimmer extends StatefulWidget {
  const SkeletonShimmer({
    super.key,
    required this.child,
  });

  final Widget child;

  @override
  State<SkeletonShimmer> createState() => _SkeletonShimmerState();
}

class _SkeletonShimmerState extends State<SkeletonShimmer>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1450),
  )..repeat();

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final baseColor =
        isDark ? const Color(0xFF2B313C) : const Color(0xFFDCE2EA);
    final highlightColor =
        isDark ? const Color(0xFF3E4656) : const Color(0xFFF3F6FA);

    return AnimatedBuilder(
      animation: _controller,
      builder: (context, child) {
        final slide = _controller.value * 2.0 - 0.5;
        return ShaderMask(
          blendMode: BlendMode.srcATop,
          shaderCallback: (bounds) {
            return LinearGradient(
              begin: Alignment(-1.0 + slide, -0.2),
              end: Alignment(0.2 + slide, 0.2),
              colors: [baseColor, highlightColor, baseColor],
              stops: const [0.1, 0.5, 0.9],
            ).createShader(bounds);
          },
          child: child,
        );
      },
      child: widget.child,
    );
  }
}

/// Placeholder A4 sheet lines rendered inside [SkeletonShimmer].
class A4SkeletonSheet extends StatelessWidget {
  const A4SkeletonSheet({super.key});

  @override
  Widget build(BuildContext context) {
    final barColor = Theme.of(context).brightness == Brightness.dark
        ? const Color(0xFF2E3440)
        : const Color(0xFFD8E0E9);

    return AspectRatio(
      aspectRatio: 210 / 297,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 22, vertical: 26),
        decoration: BoxDecoration(
          color: Theme.of(context).brightness == Brightness.dark
              ? const Color(0xFF232830)
              : Colors.white,
          borderRadius: BorderRadius.circular(8),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withValues(alpha: 0.28),
              blurRadius: 28,
              offset: const Offset(0, 12),
            ),
          ],
        ),
        child: SkeletonShimmer(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _bar(widthFactor: 0.55, height: 10, color: barColor),
              const SizedBox(height: 18),
              for (int row = 0; row < 9; row++) ...[
                Row(
                  children: [
                    _pill(width: 28 + (row % 3) * 10, color: barColor),
                    const SizedBox(width: 8),
                    _pill(width: 34 + ((row + 1) % 3) * 8, color: barColor),
                    const SizedBox(width: 8),
                    _pill(width: 26 + ((row + 2) % 3) * 12, color: barColor),
                    const Spacer(),
                    _pill(width: 30, color: barColor),
                  ],
                ),
                const SizedBox(height: 18),
              ],
            ],
          ),
        ),
      ),
    );
  }

  Widget _bar({
    required double widthFactor,
    required double height,
    required Color color,
  }) {
    return FractionallySizedBox(
      widthFactor: widthFactor,
      child: Container(
        height: height,
        decoration: BoxDecoration(
          color: color,
          borderRadius: BorderRadius.circular(6),
        ),
      ),
    );
  }

  Widget _pill({required double width, required Color color}) {
    return Container(
      width: width,
      height: 12,
      decoration: BoxDecoration(
        color: color,
        borderRadius: BorderRadius.circular(6),
      ),
    );
  }
}
