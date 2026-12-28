import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:splyzo_ui/splyzo_ui.dart';

void main() {
  test('Fresh Green tokens match Kabir-approved design', () {
    expect(SplyzoColors.primary, const Color(0xFF1E9E4A));
    expect(SplyzoColors.orange, const Color(0xFFFF7A00));
    expect(SplyzoColors.background, const Color(0xFFF6FBF3));
    final theme = SplyzoTheme.light();
    expect(theme.colorScheme.primary, SplyzoColors.primary);
    expect(theme.scaffoldBackgroundColor, SplyzoColors.background);
    expect(theme.useMaterial3, isTrue);
  });

  testWidgets('shared widgets render and stepper reports changes', (
    tester,
  ) async {
    var quantity = 1;
    await tester.pumpWidget(
      MaterialApp(
        theme: SplyzoTheme.light(),
        home: Scaffold(
          body: StatefulBuilder(
            builder: (context, setState) => Column(
              children: [
                const SplyzoSectionTitle(title: 'Orders', subtitle: 'Today'),
                const SplyzoStatusChip(
                  label: 'Pending',
                  tone: SplyzoStatusTone.warning,
                ),
                const SplyzoEmptyState(
                  title: 'No orders yet',
                  message: 'New orders appear here.',
                ),
                SplyzoQuantityStepper(
                  quantity: quantity,
                  onChanged: (value) => setState(() => quantity = value),
                ),
              ],
            ),
          ),
        ),
      ),
    );
    expect(find.text('Orders'), findsOneWidget);
    expect(find.text('Pending'), findsOneWidget);
    expect(find.text('No orders yet'), findsOneWidget);
    await tester.tap(find.byTooltip('Increase quantity'));
    await tester.pump();
    expect(quantity, 2);
    expect(find.text('2'), findsOneWidget);
  });

  test('language strings simple Hindi Hinglish English', () {
    expect(const SplyzoStrings(SplyzoLanguage.english).orders, 'Orders');
    expect(const SplyzoStrings(SplyzoLanguage.hindi).orders, 'ऑर्डर');
    expect(const SplyzoStrings(SplyzoLanguage.hinglish).profile, 'Meri dukaan');
    expect(SplyzoLanguage.fromCode('hi'), SplyzoLanguage.hindi);
    expect(SplyzoLanguage.fromCode('bad'), SplyzoLanguage.english);
  });
}
