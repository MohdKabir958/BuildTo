import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vendor_app/v21/design/buildto_components.dart';
import 'package:vendor_app/v21/design/buildto_theme.dart';

double contrast(Color a, Color b) {
  final x = a.computeLuminance(), y = b.computeLuminance();
  return (x > y ? x + .05 : y + .05) / (x > y ? y + .05 : x + .05);
}

void main() {
  test('supplier essential text meets 4.5 contrast ratio', () {
    expect(contrast(BuildToPalette.white, BuildToPalette.navy),
        greaterThanOrEqualTo(4.5));
    expect(contrast(BuildToPalette.muted, BuildToPalette.canvas),
        greaterThanOrEqualTo(4.5));
    expect(contrast(BuildToPalette.blue, BuildToPalette.sky),
        greaterThanOrEqualTo(4.5));
    expect(contrast(BuildToPalette.success, BuildToPalette.successTint),
        greaterThanOrEqualTo(4.5));
    expect(contrast(BuildToPalette.danger, BuildToPalette.dangerTint),
        greaterThanOrEqualTo(4.5));
    expect(contrast(BuildToPalette.warning, BuildToPalette.warningTint),
        greaterThanOrEqualTo(4.5));
  });

  testWidgets('supplier buttons and status labels wrap at large text',
      (tester) async {
    tester.view.physicalSize = const Size(320, 680);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    var tapped = false;
    await tester.pumpWidget(MaterialApp(
      theme: BuildToTheme.light(),
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(context).copyWith(
          textScaler: const TextScaler.linear(2),
        ),
        child: child!,
      ),
      home: Scaffold(
        body: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            BuildToPrimaryButton(
              label: 'Record actual returned material quantities',
              icon: Icons.inventory_2_outlined,
              onPressed: () => tapped = true,
            ),
            const BuildToStatusChip(
              label: 'Awaiting independent physical receipt review',
              status: BuildToStatus.pending,
            ),
          ],
        ),
      ),
    ));
    final button = find.byType(ElevatedButton);
    expect(tester.getSize(button).height, greaterThanOrEqualTo(48));
    expect(tester.getSize(button).width, greaterThanOrEqualTo(48));
    await tester.tap(button);
    expect(tapped, isTrue);
    expect(tester.takeException(), isNull);
  });
}
