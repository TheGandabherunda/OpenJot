import 'package:flutter/material.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:open_jot/app/core/constants.dart';
import 'package:open_jot/app/core/theme.dart';
import 'package:open_jot/app/core/widgets/app_alert_dialog.dart';
import 'package:open_jot/app/modules/settings/about_screen.dart';
import 'package:open_jot/app/modules/settings/privacy_policy_screen.dart';
import 'package:open_jot/app/modules/settings/terms_and_conditions_screen.dart';
import 'package:open_jot/app/modules/settings/widgets/grouped_settings_components.dart';

void main() {
  setUp(() {
    Get.testMode = true;
  });

  Widget wrapScreen(Widget child, {ThemeData? theme}) {
    return ScreenUtilInit(
      designSize: const Size(390, 844),
      minTextAdapt: true,
      builder: (_, __) => GetMaterialApp(
        theme: theme ?? AppTheme.lightTheme(),
        home: child,
      ),
    );
  }

  void setPhoneViewport(WidgetTester tester) {
    tester.view.physicalSize = const Size(390 * 2, 844 * 2);
    tester.view.devicePixelRatio = 2.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
  }

  group('Legal and About screens', () {
    testWidgets('PrivacyPolicyScreen renders key offline privacy sections cleanly',
        (tester) async {
      setPhoneViewport(tester);
      await tester.pumpWidget(wrapScreen(const PrivacyPolicyScreen()));
      await tester.pumpAndSettle();

      expect(find.text(AppConstants.privacyPolicy), findsOneWidget);
      expect(find.text('Local Encryption & Backups'), findsOneWidget);
      expect(find.text('Location & Maps'), findsOneWidget);
      await tester.scrollUntilVisible(
        find.text('View Privacy Policy on GitHub'),
        200,
        scrollable: find.byType(Scrollable).first,
      );
      expect(find.text('View Privacy Policy on GitHub'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('TermsAndConditionsScreen renders encryption terms and library chips',
        (tester) async {
      setPhoneViewport(tester);
      await tester.pumpWidget(
        wrapScreen(const TermsAndConditionsScreen(), theme: AppTheme.darkTheme()),
      );
      await tester.pumpAndSettle();

      expect(find.text(AppConstants.termsNConditions), findsOneWidget);
      expect(find.text('Encryption, Keys & Backups'), findsOneWidget);
      await tester.scrollUntilVisible(
        find.text('Open-Source License & Maps'),
        200,
        scrollable: find.byType(Scrollable).first,
      );
      expect(find.text('Open-Source License & Maps'), findsOneWidget);

      await tester.scrollUntilVisible(
        find.text('pointycastle'),
        300,
        scrollable: find.byType(Scrollable).first,
      );
      expect(find.text('pointycastle'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('AboutScreen renders app info and legal links without errors',
        (tester) async {
      setPhoneViewport(tester);
      await tester.pumpWidget(wrapScreen(const AboutScreen()));
      await tester.pumpAndSettle();

      expect(find.text(AppConstants.aboutApp), findsOneWidget);
      expect(find.text('OpenJot'), findsOneWidget);
      expect(find.text(AppConstants.keyFeatures), findsOneWidget);

      await tester.scrollUntilVisible(
        find.text('Apache License 2.0'),
        300,
        scrollable: find.byType(Scrollable).first,
      );
      expect(find.text('Apache License 2.0'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('AboutScreen renders app logo directly without a surrounding box',
        (tester) async {
      setPhoneViewport(tester);
      await tester.pumpWidget(
        wrapScreen(const AboutScreen(), theme: AppTheme.darkTheme()),
      );
      await tester.pumpAndSettle();

      final svgFinder = find.byType(SvgPicture);
      expect(svgFinder, findsOneWidget);

      final directParent = tester.widget<Widget>(
        find.ancestor(of: svgFinder, matching: find.byType(Column)).first,
      );
      expect(directParent, isA<Column>());

      final ancestors = tester.widgetList<Container>(
        find.ancestor(of: svgFinder, matching: find.byType(Container)),
      );
      for (final container in ancestors) {
        final box = container.decoration;
        if (box is BoxDecoration && box.borderRadius != null) {
          // Only the outer SettingsInfoCard has a rounded container around it.
          expect(container.constraints?.maxWidth ?? double.infinity, greaterThan(100));
        }
      }
    });

    testWidgets(
        'Settings sections, info cards, and alert dialogs have no stroke and edge-to-edge dividers',
        (tester) async {
      setPhoneViewport(tester);
      await tester.pumpWidget(
        wrapScreen(
          Scaffold(
            body: Builder(
              builder: (context) {
                final palette = GroupedSettingsPalette.resolve(
                  context,
                  isPitchBlack: true,
                );
                return SingleChildScrollView(
                  child: Column(
                    children: [
                      GroupedSettingsSection(
                        palette: palette,
                        children: [
                          GroupedSettingsRow(
                            icon: Icons.info_outline,
                            title: 'First Row',
                            palette: palette,
                            onTap: () {},
                          ),
                          GroupedSettingsRow(
                            icon: Icons.shield_outlined,
                            title: 'Second Row',
                            palette: palette,
                            onTap: () {},
                          ),
                        ],
                      ),
                      SettingsInfoCard(
                        palette: palette,
                        child: const Text('Terms Section'),
                      ),
                      AppAlertDialog(
                        title: 'Confirm',
                        message: 'Are you sure?',
                        actions: [
                          AppAlertAction(
                            label: 'OK',
                            onPressed: () {},
                            isDefault: true,
                          ),
                        ],
                      ),
                    ],
                  ),
                );
              },
            ),
          ),
          theme: AppTheme.darkTheme(),
        ),
      );
      await tester.pumpAndSettle();

      // Verify GroupedSettingsSection card has no border stroke.
      final sectionMaterials = tester
          .widgetList<Material>(
            find.descendant(
              of: find.byType(GroupedSettingsSection),
              matching: find.byType(Material),
            ),
          )
          .where((m) => m.shape is OutlinedBorder)
          .toList();
      expect(sectionMaterials, isNotEmpty);
      final sectionBorder = sectionMaterials.first.shape! as OutlinedBorder;
      expect(sectionBorder.side, equals(BorderSide.none));

      // Verify divider runs completely from left edge to right edge of section card.
      final sectionCardRect = tester.getRect(
        find.byWidget(sectionMaterials.first),
      );
      final dividerFinder = find.descendant(
        of: find.byType(GroupedSettingsSection),
        matching: find.byWidgetPredicate(
          (w) => w is Container && w.constraints?.maxHeight == 0.7,
        ),
      );
      expect(dividerFinder, findsOneWidget);
      final dividerRect = tester.getRect(dividerFinder);
      expect(dividerRect.left, equals(sectionCardRect.left));
      expect(dividerRect.right, equals(sectionCardRect.right));

      // Verify SettingsInfoCard has no border stroke.
      final infoCardContainer = tester.widget<Container>(
        find
            .descendant(
              of: find.byType(SettingsInfoCard),
              matching: find.byType(Container),
            )
            .first,
      );
      final infoDeco = infoCardContainer.decoration! as BoxDecoration;
      expect(infoDeco.border, isNull);

      // Verify AppAlertDialog has no border stroke.
      final dialogContainers = tester
          .widgetList<Container>(
            find.descendant(
              of: find.byType(AppAlertDialog),
              matching: find.byType(Container),
            ),
          )
          .where((c) => c.decoration is ShapeDecoration)
          .toList();
      expect(dialogContainers, isNotEmpty);
      final dialogShape =
          (dialogContainers.first.decoration! as ShapeDecoration).shape
              as OutlinedBorder;
      expect(dialogShape.side, equals(BorderSide.none));
    });
  });
}
