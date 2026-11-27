import 'package:flutter/material.dart';

class LockIndicatorPill extends StatelessWidget {
  final double progress;
  final bool locked;

  const LockIndicatorPill({
    super.key,
    required this.progress,
    this.locked = false,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final primary = theme.primaryColor;

    if (locked) {
      return Container(
        width: 44,
        height: 44,
        decoration: BoxDecoration(
          color: theme.colorScheme.surface,
          shape: BoxShape.circle,
          border: Border.all(
            color: primary.withValues(alpha: 0.55),
            width: 1.5,
          ),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withValues(alpha: 0.14),
              blurRadius: 10,
              offset: const Offset(0, 3),
            ),
          ],
        ),
        child: Center(
          child: Container(
            width: 30,
            height: 30,
            decoration: BoxDecoration(
              color: primary.withValues(alpha: 0.12),
              shape: BoxShape.circle,
            ),
            child: Icon(Icons.lock_rounded, color: primary, size: 19),
          ),
        ),
      );
    }

    final travel = 22.0 * (1 - progress);
    return Transform.translate(
      offset: Offset(0, travel),
      child: Container(
        width: 38,
        padding: const EdgeInsets.symmetric(vertical: 8),
        decoration: BoxDecoration(
          color: theme.scaffoldBackgroundColor,
          borderRadius: BorderRadius.circular(20),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withValues(alpha: 0.15),
              blurRadius: 8,
            ),
          ],
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              Icons.keyboard_arrow_up_rounded,
              color: primary.withValues(alpha: 0.5 + progress * 0.5),
              size: 18,
            ),
            const SizedBox(height: 2),
            Icon(Icons.lock_outline_rounded, color: primary, size: 20),
          ],
        ),
      ),
    );
  }
}
