import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vendor_app/v21/screens/supplier_shell.dart';
import 'package:vendor_app/v21/design/buildto_components.dart';
import 'package:vendor_app/v21/design/buildto_theme.dart';

Future<void> pumpPhone(
  WidgetTester tester,
  Size size, {
  double scale = 1,
}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(() {
    tester.view.resetPhysicalSize();
    tester.view.resetDevicePixelRatio();
  });
  await tester.pumpWidget(MediaQuery(
    data: MediaQueryData(size: size, textScaler: TextScaler.linear(scale)),
    child: const BuildToSupplierPreviewApp(),
  ));
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('Splyzo navigation presents the approved five supplier tabs',
      (tester) async {
    await pumpPhone(tester, const Size(393, 852));
    expect(find.bySemanticsLabel('Splyzo'), findsOneWidget);
    final logo = find.byKey(const Key('splyzo-supplier-appbar-logo'));
    expect(logo, findsOneWidget);
    expect(
      (tester.widget<Image>(logo).image as AssetImage).assetName,
      'assets/images/splyzo_appbar_logo.webp',
    );
    expect(find.text('Construction materials, managed with confidence.'),
        findsOneWidget);
    expect(find.text('Your supplier workspace'), findsOneWidget);
    expect(find.text('SPLYZO SUPPLIER'), findsOneWidget);
    for (final name in ['Home', 'Orders', 'Products', 'Stock', 'More']) {
      expect(find.text(name), findsWidgets);
    }
    expect(tester.takeException(), isNull);
  });

  testWidgets('supplier tabs switch to honest access-required states',
      (tester) async {
    await pumpPhone(tester, const Size(393, 852));
    await tester.tap(find.text('Orders').last);
    await tester.pumpAndSettle();
    expect(find.text('Orders'), findsWidgets);
    expect(find.text('Secure workspace'), findsOneWidget);
    expect(find.textContaining('Sign in with an approved supplier account'),
        findsWidgets);
    await tester.tap(find.text('Stock').last);
    await tester.pumpAndSettle();
    expect(find.text('Warehouse stock'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('mobile layouts and large text do not overflow the shell',
      (tester) async {
    for (final size in [
      const Size(320, 800),
      const Size(360, 800),
      const Size(393, 852),
      const Size(412, 915)
    ]) {
      await pumpPhone(tester, size);
      final logo = find.byKey(const Key('splyzo-supplier-appbar-logo'));
      expect(logo, findsOneWidget);
      expect(tester.getRect(logo).right, lessThanOrEqualTo(size.width));
      expect(tester.takeException(), isNull, reason: 'overflow at $size');
      await tester.tap(find.text('More').last);
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    }
    await pumpPhone(tester, const Size(393, 852), scale: 1.5);
    expect(tester.takeException(), isNull);
  });

  testWidgets('design tokens and primitive status remain readable',
      (tester) async {
    await tester.pumpWidget(MaterialApp(
      theme: BuildToTheme.light(),
      home: const Scaffold(
          body: Center(
              child: BuildToStatusChip(
        label: 'Approval pending',
        status: BuildToStatus.pending,
      ))),
    ));
    expect(find.text('Approval pending'), findsOneWidget);
    // Fresh Green primaryDark (Kabir decision 2026-12-28).
    expect(BuildToPalette.navy, const Color(0xFF147A38));
    expect(tester.takeException(), isNull);
  });

  testWidgets('no mock money or orders displayed as live values',
      (tester) async {
    await pumpPhone(tester, const Size(393, 852));
    await tester.scrollUntilVisible(
      find.text('Account connection required'),
      180,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.pumpAndSettle();
    expect(find.text('Account connection required'), findsOneWidget);
    expect(find.textContaining('No sample business figures'), findsOneWidget);
    expect(find.textContaining('₹'), findsNothing);
    expect(find.text('Order placed successfully'), findsNothing);
  });
}
