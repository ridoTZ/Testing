import 'dart:math';
import 'package:flutter/material.dart';

/// Circular reveal (radial reveal) page route.
/// Expands a circle from [center] until it covers the screen, clipping the new page.
/// Duration ~500ms, easeOut.
class CircularRevealRoute extends PageRouteBuilder {
  final Offset? center;
  final Duration duration;

  CircularRevealRoute({
    required WidgetBuilder pageBuilder,
    this.center,
    this.duration = const Duration(milliseconds: 550),
  }) : super(
          pageBuilder: (context, animation, secondaryAnimation) =>
              Builder(builder: pageBuilder),
          transitionDuration: duration,
          reverseTransitionDuration: const Duration(milliseconds: 350),
          transitionsBuilder: (context, animation, secondaryAnimation, child) {
            final curved = CurvedAnimation(
              parent: animation,
              curve: Curves.easeOut,
            );
            return LayoutBuilder(
              builder: (context, constraints) {
                final size = Size(constraints.maxWidth, constraints.maxHeight);
                final revealCenter =
                    center ?? Offset(size.width / 2, size.height / 2);
                final maxRadius = sqrt(
                        size.width * size.width + size.height * size.height) *
                    1.1;
                return AnimatedBuilder(
                  animation: curved,
                  builder: (context, _) {
                    final radius = maxRadius * curved.value;
                    return ClipPath(
                      clipper: _CircleRevealClipper(
                        center: revealCenter,
                        radius: radius,
                      ),
                      child: child,
                    );
                  },
                  child: child,
                );
              },
            );
          },
        );
}

class _CircleRevealClipper extends CustomClipper<Path> {
  final Offset center;
  final double radius;

  _CircleRevealClipper({required this.center, required this.radius});

  @override
  Path getClip(Size size) {
    return Path()..addOval(Rect.fromCircle(center: center, radius: radius));
  }

  @override
  bool shouldReclip(covariant _CircleRevealClipper oldClipper) {
    return oldClipper.center != center || oldClipper.radius != radius;
  }
}

/// Pushes a route with circular reveal from center.
void pushWithCircularReveal(
  BuildContext context,
  Widget page, {
  Offset? center,
}) {
  Navigator.push(
    context,
    CircularRevealRoute(
      pageBuilder: (_) => page,
      center: center,
    ),
  );
}

/// Replaces current route with circular reveal from center.
void pushReplacementWithCircularReveal(
  BuildContext context,
  Widget page, {
  Offset? center,
}) {
  Navigator.pushReplacement(
    context,
    CircularRevealRoute(
      pageBuilder: (_) => page,
      center: center,
    ),
  );
}
