import 'package:flutter/material.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:flutter_svg/svg.dart';
import 'package:get/get.dart';
import 'package:open_jot/app/core/constants.dart';
import 'package:open_jot/app/core/widgets/custom_button.dart';

import '../../core/theme.dart';
import '../../core/widgets/tile.dart';
import 'onboarding_controller.dart';

class OnboardingView extends GetView<OnboardingController> {
  const OnboardingView({super.key});

  @override
  Widget build(BuildContext context) {
    final appThemeColors = AppTheme.colorsOf(context);

    return Scaffold(
      backgroundColor: appThemeColors.grey7,
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(16.0),
          child: _OnboardingContent(
            appThemeColors: appThemeColors,
            controller: controller,
          ),
        ),
      ),
    );
  }
}

class _OnboardingContent extends StatelessWidget {
  final dynamic appThemeColors;
  final OnboardingController controller;

  const _OnboardingContent({
    required this.appThemeColors,
    required this.controller,
  });

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.center,
      children: [
        // App Icon
        _AnimatedElement(
          delay: const Duration(milliseconds: 200),
          child: Column(
            children: [
              SizedBox(height: 80.sp),
              SvgPicture.asset(
                'assets/app_icon.svg',
                height: 150.sp,
              ),
              SizedBox(height: 48.sp),
            ],
          ),
        ),

        // Welcome Text
        _AnimatedElement(
          delay: const Duration(milliseconds: 400),
          child: Padding(
            padding: EdgeInsets.symmetric(horizontal: 16.sp),
            child: Text(
              AppConstants.welcomeToOpenJot.tr,
              style: TextStyle(
                fontFamily: AppConstants.font,
                fontWeight: FontWeight.bold,
                fontSize: 32.sp,
                letterSpacing: -0.2,
              ),
              textAlign: TextAlign.center,
            ),
          ),
        ),

        const SizedBox(height: 16),

        // Feature Tiles
        _AnimatedElement(
          delay: const Duration(milliseconds: 600),
          child: Tile(
            iconColor: appThemeColors.primary,
            textColor: appThemeColors.grey1,
            iconSize: 32.sp,
            title: AppConstants.feature1.tr,
            icon: Icons.auto_fix_high_outlined,
            fontSize: 16.sp,
          ),
        ),
        _AnimatedElement(
          delay: const Duration(milliseconds: 800),
          child: Tile(
            iconColor: appThemeColors.primary,
            textColor: appThemeColors.grey1,
            iconSize: 32.sp,
            title: AppConstants.feature2.tr,
            icon: Icons.sentiment_satisfied_alt_rounded,
            fontSize: 16.sp,
          ),
        ),
        _AnimatedElement(
          delay: const Duration(milliseconds: 1000),
          child: Tile(
            iconColor: appThemeColors.primary,
            textColor: appThemeColors.grey1,
            iconSize: 32.sp,
            fontSize: 16.sp,
            title: AppConstants.feature3.tr,
            icon: Icons.lock_outlined,
          ),
        ),

        const Spacer(),

        // Continue Button
        _AnimatedElement(
          delay: const Duration(milliseconds: 1200),
          child: Column(
            children: [
              Padding(
                padding: EdgeInsets.symmetric(horizontal: 24.sp),
                child: CustomButton(
                  expandWidth: true,
                  text: AppConstants.continueButton.tr,
                  color: appThemeColors.primary,
                  textColor: appThemeColors.onPrimary,
                  onPressed: () {
                    controller.navigateToHome();
                  },
                  textPadding: EdgeInsets.symmetric(
                    horizontal: 56.sp,
                    vertical: 14.sp,
                  ),
                ),
              ),
              SizedBox(height: 24.sp),
            ],
          ),
        ),
      ],
    );
  }
}

// Custom animated element widget with blur, fade-in, and slide-up effect
class _AnimatedElement extends StatefulWidget {
  final Widget child;
  final Duration delay;
  // Removed unused 'duration' parameter

  const _AnimatedElement({
    required this.child,
    required this.delay,
  });

  @override
  State<_AnimatedElement> createState() => _AnimatedElementState();
}

class _AnimatedElementState extends State<_AnimatedElement>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;
  late final Animation<double> _fadeAnimation;
  late final Animation<Offset> _slideAnimation;

  @override
  void initState() {
    super.initState();

    _controller = AnimationController(
      duration: const Duration(milliseconds: 650),
      vsync: this,
    );

    _fadeAnimation = CurvedAnimation(
      parent: _controller,
      curve: Curves.easeOut,
    );

    _slideAnimation = Tween<Offset>(
      begin: const Offset(0, 0.08),
      end: Offset.zero,
    ).animate(CurvedAnimation(
      parent: _controller,
      curve: const Interval(0.0, 0.85, curve: Curves.easeOutCubic),
    ));

    Future.delayed(widget.delay, () {
      if (mounted) {
        _controller.forward();
      }
    });
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return RepaintBoundary(
      child: FadeTransition(
        opacity: _fadeAnimation,
        child: SlideTransition(
          position: _slideAnimation,
          child: widget.child,
        ),
      ),
    );
  }
}