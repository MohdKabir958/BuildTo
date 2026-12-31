import 'dart:async';
import 'dart:io';
import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:splyzo_ui/splyzo_ui.dart';

void main() {
  test('Fresh Green tokens match Kabir-approved design', () {
    expect(SplyzoColors.primary, const Color(0xFF1E9E4A));
    expect(SplyzoColors.orange, const Color(0xFFFF7A00));
    expect(SplyzoColors.background, const Color(0xFFF6FBF3));
    final theme = SplyzoTheme.light();
    expect(theme.colorScheme.primary, SplyzoColors.primaryText);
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

  test('contrast AA for text colours', () {
    double channel(double v) => v <= 0.03928
        ? v / 12.92
        : math.pow((v + 0.055) / 1.055, 2.4).toDouble();
    double luminance(Color c) {
      final v = c.toARGB32();
      return 0.2126 * channel(((v >> 16) & 0xff) / 255) +
          0.7152 * channel(((v >> 8) & 0xff) / 255) +
          0.0722 * channel((v & 0xff) / 255);
    }

    double ratio(Color a, Color b) {
      final l1 = luminance(a), l2 = luminance(b);
      final hi = l1 > l2 ? l1 : l2, lo = l1 > l2 ? l2 : l1;
      return (hi + 0.05) / (lo + 0.05);
    }

    for (final fg in [
      SplyzoColors.primaryText,
      SplyzoColors.orangeDark,
      SplyzoColors.textDark,
      SplyzoColors.textGrey,
      SplyzoColors.danger,
      SplyzoColors.warning,
    ]) {
      expect(ratio(fg, Colors.white), greaterThanOrEqualTo(4.5),
          reason: '$fg on white');
    }
    expect(ratio(SplyzoColors.orangeDark, SplyzoColors.accentSoft),
        greaterThanOrEqualTo(4.5));
    expect(ratio(SplyzoColors.primaryText, SplyzoColors.mintSoft),
        greaterThanOrEqualTo(4.5));
    // Full matrix: text on every surface, white on every fill/gradient end.
    for (final bg in [
      Colors.white,
      SplyzoColors.background,
      SplyzoColors.mintSoft
    ]) {
      for (final fg in [
        SplyzoColors.primaryText,
        SplyzoColors.orangeDark,
        SplyzoColors.textDark,
        SplyzoColors.textGrey,
        SplyzoColors.danger,
        SplyzoColors.warning
      ]) {
        expect(ratio(fg, bg), greaterThanOrEqualTo(4.5), reason: '$fg on $bg');
      }
      // UI boundaries (border/focus) need >=3:1, not decoration-light.
      expect(ratio(SplyzoColors.border, bg), greaterThanOrEqualTo(3),
          reason: 'border on $bg');
    }
    for (final fill in [
      SplyzoColors.primaryText,
      SplyzoColors.orangeDark,
      SplyzoColors.danger,
      const Color(0xFF1B7A3D)
    ]) {
      expect(ratio(Colors.white, fill), greaterThanOrEqualTo(4.5),
          reason: 'white on $fill');
    }
    for (final c in SplyzoColors.freshGradient.colors) {
      expect(ratio(Colors.white, c), greaterThanOrEqualTo(4.5),
          reason: 'white on gradient $c');
    }
    expect(ratio(SplyzoColors.warning, SplyzoColors.warningTint),
        greaterThanOrEqualTo(4.5));
    expect(ratio(SplyzoColors.danger, SplyzoColors.dangerTint),
        greaterThanOrEqualTo(4.5));
  });

  testWidgets('selected chip white label on green, not green-on-green',
      (tester) async {
    await tester.pumpWidget(MaterialApp(
      theme: SplyzoTheme.light(),
      home: const Scaffold(
          body: ChoiceChip(
              label: Text('Cement'), selected: true, onSelected: _noopBool)),
    ));
    final chip = SplyzoTheme.light().chipTheme;
    expect(chip.selectedColor, SplyzoColors.primaryText);
    expect(chip.secondaryLabelStyle?.color, Colors.white);
    expect(chip.checkmarkColor, Colors.white);
    expect(find.text('Cement'), findsOneWidget);
  });

  test('SerializedLanguageSaver: last pick wins, failure does not block',
      () async {
    final written = <String>[];
    final gates = {
      for (final l in SplyzoLanguage.values) l.code: Completer<void>(),
    };
    final saver = SerializedLanguageSaver((language) async {
      await gates[language.code]!.future;
      if (language == SplyzoLanguage.hindi) throw StateError('disk full');
      written.add(language.code);
    });
    // Pick Hindi (slow, will fail), then Hinglish, then English.
    final hindiSave = saver.save(SplyzoLanguage.hindi);
    final hinglishSave = saver.save(SplyzoLanguage.hinglish);
    final englishSave = saver.save(SplyzoLanguage.english);
    // Completing later writes first must not let them run out of order.
    gates['en']!.complete();
    gates['hinglish']!.complete();
    await Future<void>.delayed(Duration.zero);
    expect(written, isEmpty);
    gates['hi']!.complete();
    await expectLater(hindiSave, throwsStateError);
    await hinglishSave;
    await englishSave;
    expect(written, ['hinglish', 'en']);
  });

  // String names in allValues order, derived from the source so the
  // count can never go stale: every `String get` in SplyzoStrings must
  // be listed in allValues exactly once, and vice versa.
  List<String> stringNames() {
    final source = File('lib/src/splyzo_language.dart').readAsStringSync();
    final getters = RegExp(r'String get ([a-zA-Z][a-zA-Z0-9]*)')
        .allMatches(source)
        .map((m) => m.group(1)!)
        .toList();
    final allValues =
        source.substring(source.indexOf('List<String> get allValues'));
    final listed = RegExp(r'^\s+([a-zA-Z][a-zA-Z0-9]*),$', multiLine: true)
        .allMatches(allValues.substring(0, allValues.indexOf('];')))
        .map((m) => m.group(1)!)
        .toList();
    expect(listed.toSet(), getters.toSet(),
        reason: 'allValues must list every SplyzoStrings getter');
    expect(listed.length, getters.length,
        reason: 'allValues must not list a getter twice');
    return listed;
  }

  test('missing translation check all languages', () {
    final names = stringNames();
    for (final lang in SplyzoLanguage.values) {
      final values = SplyzoStrings(lang).allValues;
      expect(values.length, names.length,
          reason: 'allValues must list every string');
      for (var i = 0; i < values.length; i++) {
        expect(values[i].trim(), isNotEmpty,
            reason: '${lang.code} ${names[i]} missing translation');
      }
    }
  });

  test('Hindi Devanagari >=95%, Hinglish differs from English', () {
    final names = stringNames();
    final english = const SplyzoStrings(SplyzoLanguage.english).allValues;
    final hindi = const SplyzoStrings(SplyzoLanguage.hindi).allValues;
    final hinglish = const SplyzoStrings(SplyzoLanguage.hinglish).allValues;
    // Explicit allowlists, by string name. Hindi: strings allowed to
    // have no Devanagari (currently none; at most 5% may ever be added).
    const hindiNoDevanagariAllowlist = <String>{};
    // Hinglish: loanwords/proper nouns identical in Roman Hindi.
    const hinglishSameAsEnglishAllowlist = <String>{
      'home', // Home
      'stock', // Stock
      'mobileNumber', // Mobile number
      'gstType', // GST type
      'gstNumber', // GST number
      'gstRegular', // GST regular
      'gstComposition', // GST composition
      'gstExempt', // GST exempt
      'pinCode', // PIN code
      'whatsApp', // WhatsApp
      'deliveryFee', // Delivery charge
      'statusSuffix', // status
    };
    final devanagari = RegExp(r'[\u0900-\u097F]');
    var covered = 0;
    for (var i = 0; i < names.length; i++) {
      if (devanagari.hasMatch(hindi[i])) {
        covered++;
      } else {
        expect(hindiNoDevanagariAllowlist, contains(names[i]),
            reason: 'Hindi ${names[i]} has no Devanagari: ${hindi[i]}');
      }
      expect(hindi[i], isNot(english[i]),
          reason: 'Hindi ${names[i]} equals English');
      if (hinglish[i] == english[i]) {
        expect(hinglishSameAsEnglishAllowlist, contains(names[i]),
            reason: 'Hinglish ${names[i]} equals English: ${english[i]}');
      }
    }
    expect(covered / names.length, greaterThanOrEqualTo(0.95),
        reason: 'Hindi Devanagari coverage $covered/${names.length} below 95%');
    // Allowlist entries must stay real: no stale names hiding gaps.
    expect(hindiNoDevanagariAllowlist.length,
        lessThanOrEqualTo(names.length * 0.05));
    for (final name in hinglishSameAsEnglishAllowlist) {
      final i = names.indexOf(name);
      expect(i, greaterThanOrEqualTo(0), reason: 'stale allowlist $name');
      expect(hinglish[i], english[i],
          reason: 'allowlisted $name now differs; remove it');
    }
  });

  testWidgets('stepper semantics Hindi unit large tap text scale',
      (tester) async {
    tester.view.physicalSize = const Size(360, 640);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      const MaterialApp(
        home: SplyzoLanguageScope(
          language: SplyzoLanguage.hindi,
          child: Scaffold(
            body: MediaQuery(
              data: MediaQueryData(textScaler: TextScaler.linear(1.5)),
              child: SplyzoQuantityStepper(
                  quantity: 2, unit: 'bag', onChanged: _noop),
            ),
          ),
        ),
      ),
    );
    expect(find.byTooltip('मात्रा बढ़ाएं'), findsOneWidget);
    expect(find.byTooltip('मात्रा घटाएं'), findsOneWidget);
    expect(find.text('2 bag'), findsOneWidget);
    final size = tester.getSize(find.byTooltip('मात्रा बढ़ाएं'));
    expect(size.width, greaterThanOrEqualTo(48));
    expect(size.height, greaterThanOrEqualTo(48));
    expect(tester.takeException(), isNull);
  });

  testWidgets('white card no tap no inkwell', (tester) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: Column(children: [
            SplyzoWhiteCard(child: Text('plain')),
          ]),
        ),
      ),
    );
    expect(find.byType(InkWell), findsNothing);
    expect(find.text('plain'), findsOneWidget);
  });
  test('batch5 countdown, human delivery, phone cleaning', () {
    const en = SplyzoStrings(SplyzoLanguage.english);
    const hi = SplyzoStrings(SplyzoLanguage.hindi);
    final now = DateTime.utc(2026, 12, 28, 4); // 9:30 AM IST
    expect(splyzoCountdownText(now.add(const Duration(minutes: 45)), en, now),
        '45 min');
    expect(
        splyzoCountdownText(
            now.add(const Duration(hours: 2, minutes: 5)), en, now),
        '2 hr 5 min');
    expect(
        splyzoCountdownText(now.subtract(const Duration(minutes: 1)), hi, now),
        hi.timeOver);
    // Tomorrow 10 AM-12 PM IST = 04:30-06:30 UTC next day.
    final window = splyzoHumanDeliveryWindow(DateTime.utc(2026, 12, 29, 4, 30),
        DateTime.utc(2026, 12, 29, 6, 30), en,
        now: now);
    expect(window, 'Tomorrow, 10:00 AM – 12:00 PM');
    expect(splyzoHumanDeliveryWindow(null, now, en, now: now), isNull);
    expect(splyzoHumanDeliveryWindow(now, now, en, now: now), isNull);
    expect(splyzoCleanPhone('+91 98765 43210'), '+919876543210');
    expect(splyzoCleanPhone('123'), isNull);
    expect(splyzoCleanPhone(null), isNull);
    expect(splyzoPhoneUri('+919876543210').toString(), 'tel:+919876543210');
    expect(splyzoWhatsAppUri('+919876543210').toString(),
        'https://wa.me/919876543210');
    // Bare number: tel ok, WhatsApp must not invent a country code.
    expect(splyzoWhatsAppUri('9876543210'), isNull);
    expect(splyzoPhoneUri('9876543210').toString(), 'tel:9876543210');
  });

  testWidgets('contact actions hide without number, launch with number',
      (tester) async {
    final launched = <Uri>[];
    await tester.pumpWidget(MaterialApp(
      home: SplyzoLanguageScope(
        language: SplyzoLanguage.hinglish,
        child: Scaffold(
            body: Column(children: [
          const SplyzoContactActions(),
          SplyzoContactActions(
              phone: '+919876543210',
              launcher: (uri) async {
                launched.add(uri);
                return true;
              }),
        ])),
      ),
    ));
    expect(find.byKey(const Key('splyzo-call')), findsOneWidget);
    expect(find.text('Call karo'), findsOneWidget);
    await tester.tap(find.byKey(const Key('splyzo-whatsapp')));
    await tester.pump();
    expect(launched.single.toString(), 'https://wa.me/919876543210');
  });

  testWidgets('countdown chip shows time left and expiry', (tester) async {
    final now = DateTime.utc(2026, 12, 28, 4);
    var expired = false;
    await tester.pumpWidget(MaterialApp(
      home: SplyzoLanguageScope(
        language: SplyzoLanguage.english,
        child: Scaffold(
            body: SplyzoCountdown(
          deadline: now.add(const Duration(minutes: 30)),
          label: 'Accept order in',
          now: () => now,
          onExpired: () => expired = true,
        )),
      ),
    ));
    expect(find.text('Accept order in: 30 min'), findsOneWidget);
    expect(expired, isFalse);
  });

  test('batch7 countdown units, months, status tone and labels', () {
    const hi = SplyzoStrings(SplyzoLanguage.hindi);
    const en = SplyzoStrings(SplyzoLanguage.english);
    final now = DateTime.utc(2026, 12, 28, 4);
    expect(splyzoCountdownText(now, en, now), en.timeOver);
    expect(splyzoCountdownText(now.add(const Duration(seconds: 59)), en, now),
        '59 sec');
    expect(splyzoCountdownText(now.add(const Duration(hours: 24)), en, now),
        '24 hr');
    expect(splyzoCountdownText(now.add(const Duration(minutes: 45)), hi, now),
        '45 मिनट');
    expect(hi.monthShort(1), 'जन');
    expect(en.monthShort(12), 'Dec');
    expect(splyzoStatusTone('PENDING'), SplyzoStatusTone.pending);
    expect(splyzoStatusTone('SOME_FUTURE_STATUS'), SplyzoStatusTone.neutral);
    expect(hi.statusLabel('SOME_FUTURE_STATUS'), hi.statusUnknown);
    expect(en.statusLabel('PENDING'), 'Waiting');
    expect(SplyzoColors.pending, isNot(SplyzoColors.warning));
    expect(SplyzoColors.pendingTint, isNot(SplyzoColors.warningTint));
  });

  testWidgets('countdown restarts after expiry when deadline changes',
      (tester) async {
    var now = DateTime.utc(2026, 12, 28, 4);
    var expired = 0;
    Widget chip(DateTime deadline) => MaterialApp(
          home: SplyzoLanguageScope(
            language: SplyzoLanguage.english,
            child: Scaffold(
                body: SplyzoCountdown(
              deadline: deadline,
              label: 'Accept order in',
              now: () => now,
              onExpired: () => expired++,
            )),
          ),
        );
    await tester.pumpWidget(chip(now.add(const Duration(seconds: 2))));
    await tester.pump(const Duration(seconds: 1));
    now = now.add(const Duration(seconds: 3));
    await tester.pump(const Duration(seconds: 1));
    expect(find.text('Time is over'), findsOneWidget);
    expect(expired, 1);
    // New deadline after expiry: timer must restart and tick again.
    await tester.pumpWidget(chip(now.add(const Duration(minutes: 10))));
    await tester.pump();
    expect(find.text('Accept order in: 10 min'), findsOneWidget);
    now = now.add(const Duration(minutes: 11));
    await tester.pump(const Duration(seconds: 1));
    expect(find.text('Time is over'), findsOneWidget);
    expect(expired, 2);
  });

  testWidgets('primary button busy semantics and chip localised suffix',
      (tester) async {
    final handle = tester.ensureSemantics();
    await tester.pumpWidget(const MaterialApp(
      home: SplyzoLanguageScope(
        language: SplyzoLanguage.hindi,
        child: Scaffold(
          body: Column(children: [
            SplyzoPrimaryButton(
                label: 'ऑर्डर भेजें', onPressed: _noopVoid, busy: true),
            SplyzoStatusChip(
                label: 'इंतज़ार में', tone: SplyzoStatusTone.pending),
          ]),
        ),
      ),
    ));
    await tester.pump();
    expect(find.text('ऑर्डर भेजें'), findsOneWidget);
    expect(find.bySemanticsLabel('ऑर्डर भेजें, रुकें'), findsOneWidget);
    expect(find.bySemanticsLabel('इंतज़ार में स्थिति'), findsOneWidget);
    final button = tester.widget<ElevatedButton>(find.byType(ElevatedButton));
    expect(button.onPressed, isNull);
    handle.dispose();
  });

  test('banner highlight is not green-on-green', () {
    double channel(double v) => v <= 0.03928
        ? v / 12.92
        : math.pow((v + 0.055) / 1.055, 2.4).toDouble();
    double luminance(Color c) {
      final v = c.toARGB32();
      return 0.2126 * channel(((v >> 16) & 0xff) / 255) +
          0.7152 * channel(((v >> 8) & 0xff) / 255) +
          0.0722 * channel((v & 0xff) / 255);
    }

    double ratio(Color a, Color b) {
      final l1 = luminance(a), l2 = luminance(b);
      final hi = l1 > l2 ? l1 : l2, lo = l1 > l2 ? l2 : l1;
      return (hi + 0.05) / (lo + 0.05);
    }

    for (final bg in SplyzoColors.freshGradient.colors) {
      expect(ratio(SplyzoColors.accentOnFresh, bg), greaterThanOrEqualTo(4.5));
      expect(ratio(SplyzoColors.onFresh, bg), greaterThanOrEqualTo(4.5));
      // The old banner bug: primaryText on primaryDark was ~1:1.
      expect(ratio(SplyzoColors.primaryText, SplyzoColors.primaryDark),
          lessThan(1.1));
    }
  });
  test('language saves serialize in pick order, last choice wins', () async {
    final written = <String>[];
    final gates = <String, Completer<void>>{};
    final saver = SerializedLanguageSaver((language) async {
      final gate = Completer<void>();
      gates[language.code] = gate;
      await gate.future;
      written.add(language.code);
    });
    final first = saver.save(SplyzoLanguage.hindi);
    final second = saver.save(SplyzoLanguage.english);
    final third = saver.save(SplyzoLanguage.hinglish);
    await Future<void>.delayed(Duration.zero);
    // Only the first save has started; later picks queue behind it.
    expect(gates.keys, ['hi']);
    gates['hi']!.complete();
    await Future<void>.delayed(Duration.zero);
    expect(gates.keys, ['hi', 'en']);
    gates['en']!.complete();
    await Future<void>.delayed(Duration.zero);
    gates['hinglish']!.complete();
    await first;
    await second;
    await third;
    expect(written, ['hi', 'en', 'hinglish']);
  });

  test('a failed language save does not block the next pick', () async {
    var calls = 0;
    final saver = SerializedLanguageSaver((language) async {
      calls++;
      if (calls == 1) throw StateError('disk full');
    });
    await expectLater(
        saver.save(SplyzoLanguage.hindi), throwsA(isA<StateError>()));
    await saver.save(SplyzoLanguage.english);
    expect(calls, 2);
  });

  test('allMethodValues Hindi Devanagari, Hinglish differs', () {
    const en = SplyzoStrings(SplyzoLanguage.english);
    const hi = SplyzoStrings(SplyzoLanguage.hindi);
    const hing = SplyzoStrings(SplyzoLanguage.hinglish);
    final e = en.allMethodValues,
        h = hi.allMethodValues,
        g = hing.allMethodValues;
    expect(h.length, e.length);
    expect(g.length, e.length);
    expect(e.length, greaterThan(100));
    final devanagari = RegExp(r'[\u0900-\u097F]');
    for (var i = 0; i < e.length; i++) {
      expect(e[i].trim(), isNotEmpty, reason: 'method $i empty English');
      expect(devanagari.hasMatch(h[i]), isTrue,
          reason: 'method $i Hindi has no Devanagari: ${h[i]} (en: ${e[i]})');
      expect(h[i], isNot(e[i]), reason: 'method $i Hindi equals English');
      expect(g[i], isNot(e[i]),
          reason: 'method $i Hinglish equals English: ${e[i]}');
    }
  });

  test('humanisers localize raw enum, role and status codes', () {
    const en = SplyzoStrings(SplyzoLanguage.english);
    const hi = SplyzoStrings(SplyzoLanguage.hindi);
    // Roles: never the raw upper-case enum name.
    for (final role in [
      'owner',
      'manager',
      'catalog',
      'inventory',
      'fulfillment',
      'finance',
      'viewer',
      'admin',
      'customer',
      'supplier',
      'unknown-role',
    ]) {
      expect(en.roleNameLabel(role), isNot(role.toUpperCase()));
      expect(hi.roleNameLabel(role), contains(RegExp(r'[\u0900-\u097F]')),
          reason: 'role $role Hindi');
    }
    expect(en.roleNameLabel('owner'), 'Shop owner');
    // Statuses: known codes humanised, unknown never raw in Hindi.
    for (final code in [
      'PLANNED',
      'REVISED',
      'WITHDRAWN',
      'SUSPENDED',
      'PUBLISHED',
      'HIDDEN',
      'IN_TRANSIT',
      'RECEIVED',
      'ASSIGNED',
      'WAITING_SUPPORT',
      'PARTIALLY_ACCEPTED',
      'REFUND_PENDING',
      'REFUNDED',
      'OUT_FOR_DELIVERY',
    ]) {
      expect(en.statusLabel(code), isNot(code), reason: code);
      expect(hi.statusLabel(code), contains(RegExp(r'[\u0900-\u097F]')),
          reason: 'status $code Hindi');
    }
    expect(hi.statusLabel('SOME_FUTURE_CODE'),
        contains(RegExp(r'[\u0900-\u097F]')));
    // Support topics keep the English server value, display localized.
    expect(en.supportTopicLabel('Order issue'), 'Order issue');
    expect(hi.supportTopicLabel('Order issue'),
        contains(RegExp(r'[\u0900-\u097F]')));
    // Unknown topic: generic localized label, never raw server text.
    expect(en.supportTopicLabel('Custom topic'), 'Help request');
    expect(hi.supportTopicLabel('Custom topic'),
        contains(RegExp(r'[\u0900-\u097F]')));
    // Enum label methods preserve prior English, localize Hindi.
    expect(en.shipmentStatusLabel('outForDelivery'), isNotEmpty);
    expect(hi.shipmentStatusLabel('outForDelivery'),
        contains(RegExp(r'[\u0900-\u097F]')));
    expect(en.applicationStatusLabel('underReview'), 'Under review');
    expect(en.applicationStatusLabel('changesRequested'), 'Changes needed');
    expect(hi.applicationStatusLabel('approved'),
        contains(RegExp(r'[\u0900-\u097F]')));
    expect(en.evidenceStatusLabel(''), 'Not attached');
    expect(en.stockDirectionLabel('damaged'), isNotEmpty);
    expect(hi.stockDirectionLabel('correctAdd'),
        contains(RegExp(r'[\u0900-\u097F]')));
    expect(en.storeStatusLabel('OPEN'), 'Open now');
    expect(en.shipmentStageLabel('out-for-delivery'), 'Mark out for delivery');
    expect(en.paymentMethodLabel('COD'), isNotEmpty);
    expect(hi.paymentStatusLabel('PENDING', 'PLACED'),
        contains(RegExp(r'[\u0900-\u097F]')));
  });
}

void _noop(int _) {}
void _noopVoid() {}
void _noopBool(bool _) {}
