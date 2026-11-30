import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:habit_quest/core/theme/app_theme.dart';

void main() {
  test('app bars set status bar icons that follow the theme brightness', () {
    final light = AppTheme.light.appBarTheme.systemOverlayStyle!;
    expect(light.statusBarIconBrightness, Brightness.dark);
    expect(light.statusBarBrightness, Brightness.light);
    expect(light.statusBarColor, Colors.transparent);

    final dark = AppTheme.dark.appBarTheme.systemOverlayStyle!;
    expect(dark.statusBarIconBrightness, Brightness.light);
    expect(dark.statusBarBrightness, Brightness.dark);
    expect(dark.statusBarColor, Colors.transparent);
  });

  testWidgets('a light pushed screen with an app bar asks for dark icons', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.light,
        home: Scaffold(appBar: AppBar(title: const Text('Settings'))),
      ),
    );
    final region = tester.widget<AnnotatedRegion<SystemUiOverlayStyle>>(
      find
          .descendant(
            of: find.byType(AppBar),
            matching: find.byType(AnnotatedRegion<SystemUiOverlayStyle>),
          )
          .first,
    );
    expect(region.value.statusBarIconBrightness, Brightness.dark);
  });
}
