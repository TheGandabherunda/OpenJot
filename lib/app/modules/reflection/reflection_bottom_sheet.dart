import 'dart:math';

import 'package:flutter/material.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:get/get.dart';
import 'package:modal_bottom_sheet/modal_bottom_sheet.dart';
import 'package:open_jot/app/core/constants.dart';

import '../../core/theme.dart';
import '../../core/widgets/custom_button.dart';
import '../write_journal/write_journal_bottom_sheet.dart';

class ReflectionBottomSheet extends StatefulWidget {
  const ReflectionBottomSheet({super.key});

  @override
  State<ReflectionBottomSheet> createState() => _ReflectionBottomSheetState();
}

class _ReflectionBottomSheetState extends State<ReflectionBottomSheet> {
  late String _currentPrompt;

  @override
  void initState() {
    super.initState();
    // Randomize the prompt immediately upon opening
    final random = Random();
    final index = random.nextInt(AppConstants.reflectionPrompts.length);
    _currentPrompt = AppConstants.reflectionPrompts[index];
  }

  void _shufflePrompt() {
    final random = Random();
    final index = random.nextInt(AppConstants.reflectionPrompts.length);
    setState(() {
      _currentPrompt = AppConstants.reflectionPrompts[index];
    });
  }

  @override
  Widget build(BuildContext context) {
    final appThemeColors = AppTheme.colorsOf(context);
    final screenHeight = MediaQuery.sizeOf(context).height;

    return SizedBox(
      height: screenHeight * 0.75,
      child: Material(
        child: Scaffold(
          backgroundColor: appThemeColors.grey6,
          appBar: AppBar(
            backgroundColor: Colors.transparent,
            title: const Text(''),
            elevation: 0,
            leading: Padding(
              // Add padding around the container to "shrink" it visually
              padding: const EdgeInsets.all(8.0),
              child: Container(
                decoration: BoxDecoration(
                  color: appThemeColors.grey5,
                  shape: BoxShape.circle,
                ),
                child: IconButton(
                  // The icon button's own padding might need to be removed
                  padding: EdgeInsets.zero,
                  constraints: const BoxConstraints(),
                  icon: const Icon(Icons.close),
                  iconSize: 24,
                  color: appThemeColors.grey10,
                  onPressed: () => Navigator.of(context).pop(),
                ),
              ),
            ),
          ),
          body: Column(
            children: [
              Expanded(
                child: Padding(
                  padding: const EdgeInsets.all(16.0),
                  child: Container(
                    width: double.infinity,
                    padding: const EdgeInsets.all(16.0),
                    decoration: BoxDecoration(
                      color: appThemeColors.grey7, // Or any other color
                      borderRadius: BorderRadius.circular(16.0),
                    ),
                    child: Stack(
                      children: [
                        Align(
                          alignment: AlignmentDirectional.topStart,
                          child: Container(
                            padding: const EdgeInsets.symmetric(
                                horizontal: 8, vertical: 2),
                            decoration: BoxDecoration(
                              color: appThemeColors.grey5,
                              // You can change this color
                              borderRadius: BorderRadius.circular(
                                  24.0), // You can adjust the radius
                            ),
                            child: Text(
                              AppConstants.reflectionTitle.tr,
                              style: TextStyle(
                                  color: appThemeColors.grey10,
                                  fontSize: 14,
                                  fontFamily: AppConstants.font,
                                  fontWeight: FontWeight.w500,
                                  letterSpacing: -0.2),
                            ),
                          ),
                        ),
                        Center(
                          child: Text(
                            _currentPrompt.tr,
                            textAlign: TextAlign.center,
                            style: TextStyle(
                                color: appThemeColors.grey10,
                                fontSize: 24,
                                fontFamily: AppConstants.font,
                                fontWeight: FontWeight.w800,
                                letterSpacing: -0.2),
                          ),
                        ),
                        Align(
                          alignment: AlignmentDirectional.bottomEnd,
                          child: Container(
                            decoration: BoxDecoration(
                              color: appThemeColors.grey5,
                              // Choose your background color
                              shape: BoxShape.circle,
                            ),
                            child: IconButton(
                              icon: const Icon(Icons.shuffle),
                              // You might want to set an icon color for better contrast
                              color: appThemeColors.grey10,
                              onPressed: _shufflePrompt,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
              Padding(
                padding: EdgeInsets.fromLTRB(16.w, 0, 16.w, 40.h),
                child: CustomButton(
                  expandWidth: true,
                  text: AppConstants.reflectButton.tr,
                  onPressed: () {
                    final promptText = _currentPrompt.tr;
                    final rootContext = Get.context ?? context;
                    Navigator.of(context).pop();

                    WidgetsBinding.instance.addPostFrameCallback((_) {
                      if (!rootContext.mounted) return;
                      showCupertinoModalBottomSheet(
                        context: rootContext,
                        expand: true,
                        backgroundColor: Colors.transparent,
                        bounce: true,
                        animationCurve: Curves.easeOutCubic,
                        duration: const Duration(milliseconds: 400),
                        builder: (BuildContext modalContext) {
                          return SafeArea(
                            bottom: false,
                            child: WriteJournalBottomSheet(
                              initialText: promptText,
                              isFromReflection: true,
                            ),
                          );
                        },
                      );
                    });
                  },
                  color: appThemeColors.primary,
                  textColor: appThemeColors.onPrimary,
                  textPadding: EdgeInsets.only(top: 12.h, bottom: 12.h),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}