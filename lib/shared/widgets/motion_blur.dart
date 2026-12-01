import 'dart:ui';

import 'package:flutter/material.dart';

class MotionBlurScrollHost extends StatefulWidget {
  const MotionBlurScrollHost({required this.child, super.key});

  final Widget child;

  @override
  State<MotionBlurScrollHost> createState() => _MotionBlurScrollHostState();
}

class _MotionBlurScrollHostState extends State<MotionBlurScrollHost> {
  bool _isScrolling = false;

  bool _onScrollNotification(ScrollNotification notification) {
    final isScrolling = switch (notification) {
      ScrollStartNotification() || ScrollUpdateNotification() => true,
      ScrollEndNotification() => false,
      _ => _isScrolling,
    };

    if (_isScrolling != isScrolling) {
      setState(() => _isScrolling = isScrolling);
    }
    return false;
  }

  @override
  Widget build(BuildContext context) {
    final animationsDisabled =
        MediaQuery.maybeOf(context)?.disableAnimations ?? false;

    return NotificationListener<ScrollNotification>(
      onNotification: _onScrollNotification,
      child: TweenAnimationBuilder<double>(
        tween: Tween<double>(
          begin: 0,
          end: animationsDisabled || !_isScrolling ? 0 : 0.7,
        ),
        duration: const Duration(milliseconds: 100),
        curve: Curves.easeOut,
        child: widget.child,
        builder: (context, sigma, child) {
          return ImageFiltered(
            key: const ValueKey('scroll-motion-blur-filter'),
            imageFilter: ImageFilter.blur(
              sigmaX: sigma,
              sigmaY: sigma,
              tileMode: TileMode.decal,
            ),
            enabled: sigma > 0.02,
            child: child!,
          );
        },
      ),
    );
  }
}

class MotionBlurPageTransitionsBuilder extends PageTransitionsBuilder {
  const MotionBlurPageTransitionsBuilder();

  @override
  Widget buildTransitions<T>(
    PageRoute<T> route,
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
    Widget child,
  ) {
    if (MediaQuery.maybeOf(context)?.disableAnimations ?? false) {
      return child;
    }

    final curvedAnimation = CurvedAnimation(
      parent: animation,
      curve: Curves.easeOutCubic,
      reverseCurve: Curves.easeInCubic,
    );
    final slideAnimation = Tween<Offset>(
      begin: const Offset(0.02, 0),
      end: Offset.zero,
    ).animate(curvedAnimation);

    return AnimatedBuilder(
      animation: animation,
      child: child,
      builder: (context, child) {
        final sigma = ((1 - animation.value).clamp(0.0, 1.0) * 1.4).toDouble();
        return ImageFiltered(
          key: const ValueKey('route-motion-blur-filter'),
          imageFilter: ImageFilter.blur(sigmaX: sigma, sigmaY: sigma),
          enabled: sigma > 0.02,
          child: FadeTransition(
            opacity: curvedAnimation,
            child: SlideTransition(position: slideAnimation, child: child!),
          ),
        );
      },
    );
  }
}
