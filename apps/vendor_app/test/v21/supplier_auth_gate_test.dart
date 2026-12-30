import 'dart:async';
import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:kraveo_ui/kraveo_ui.dart' show ClerkIdentity;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:vendor_app/v21/api/supplier_v21_api.dart';
import 'package:vendor_app/v21/auth/supplier_auth_controller.dart';
import 'package:vendor_app/v21/auth/supplier_auth_gate.dart';
import 'package:vendor_app/v21/auth/supplier_clerk_port.dart';
import 'package:vendor_app/v21/screens/supplier_shell.dart';

const supplier = '123e4567-e89b-12d3-a456-426614174000';
const second = '123e4567-e89b-12d3-a456-426614174001';

class UiClerk implements SupplierClerkPort {
  Future<void> Function()? initializeOverride;
  final state = ValueNotifier<ClerkIdentity>(
    const ClerkIdentity(ready: true, signedIn: false),
  );
  @override
  ValueListenable<ClerkIdentity> get identity => state;
  @override
  Future<void> initialize() async {
    await initializeOverride?.call();
  }

  @override
  Future<bool> authenticate({String mode = 'signInOrUp'}) async {
    state.value = const ClerkIdentity(
      ready: true,
      signedIn: true,
      userId: 'user_SupplierTest',
      sessionId: 'sess_SupplierTest',
      email: 'supplier@example.invalid',
    );
    return true;
  }

  @override
  Future<String?> token({bool forceRefresh = false}) async =>
      'widget-test-only';
  @override
  Future<bool> signOut() async {
    state.value = const ClerkIdentity(ready: true, signedIn: false);
    return true;
  }
}

SupplierAuthController makeController(
  UiClerk clerk, {
  bool multi = false,
  Completer<http.Response>? delayedMe,
  Future<http.Response?> Function()? onMe,
}) {
  final api = SupplierV21Api(
    origin: Uri.parse('https://buildto-v21-staging.onrender.com'),
    token: () => clerk.token(),
    httpClient: MockClient((request) async {
      if (request.url.path == '/api/v2/me') {
        if (delayedMe != null) return delayedMe.future;
        final override = await onMe?.call();
        if (override != null) return override;
        return http.Response(
          jsonEncode({
            'data': {
              'id': 'db-account',
              'displayName': 'Splyzo Verified',
              'adminRole': null,
              'suppliers': [
                {'supplierId': supplier, 'role': 'OWNER'},
                if (multi) {'supplierId': second, 'role': 'VIEWER'},
              ],
            },
          }),
          200,
        );
      }
      if (request.url.path.endsWith('/access')) {
        final id = request.url.path.split('/')[4];
        return http.Response(
          jsonEncode({
            'data': {
              'supplierId': id,
              'role': id == supplier ? 'OWNER' : 'VIEWER',
            },
          }),
          200,
        );
      }
      return http.Response('{"error":{"code":"NOT_FOUND"}}', 404);
    }),
  );
  return SupplierAuthController(clerk: clerk, api: api);
}

Future<void> pumpPhone(WidgetTester tester, Widget child, Size size) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(() {
    tester.view.resetPhysicalSize();
    tester.view.resetDevicePixelRatio();
  });
  await tester.pumpWidget(child);
  await tester.pumpAndSettle();
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  testWidgets('background checks preserve a draft and revoke changed access',
      (tester) async {
    final clerk = UiClerk();
    Completer<http.Response?>? pending;
    var checks = 0;
    final controller = makeController(clerk, onMe: () async {
      checks++;
      return pending == null ? null : await pending.future;
    });
    addTearDown(() {
      controller.dispose();
      clerk.state.dispose();
    });
    await pumpPhone(tester, BuildToSupplierV21App(controller: controller),
        const Size(393, 852));
    await controller.authenticate();
    await tester.pumpAndSettle();
    await tester.tap(find.text('Stock'));
    await tester.pumpAndSettle();
    final shell = tester.state(find.byType(BuildToSupplierShell));
    expect(
        tester.widget<NavigationBar>(find.byType(NavigationBar)).selectedIndex,
        3);
    final context = tester.element(find.byType(BuildToSupplierShell));
    unawaited(showModalBottomSheet<void>(
      context: context,
      builder: (_) => const TextField(key: Key('unsaved-material')),
    ));
    await tester.pumpAndSettle();
    final input = find.byKey(const Key('unsaved-material'));
    await tester.enterText(input, 'Cement 50 kg');
    tester.testTextInput.hide();
    final initialChecks = checks;
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pumpAndSettle();
    expect(checks, initialChecks);
    expect(find.text('Cement 50 kg'), findsOneWidget);
    expect(tester.state(find.byType(BuildToSupplierShell)), same(shell));

    pending = Completer<http.Response?>();
    for (final state in [
      AppLifecycleState.inactive,
      AppLifecycleState.hidden,
      AppLifecycleState.paused,
      AppLifecycleState.hidden,
      AppLifecycleState.inactive,
      AppLifecycleState.resumed
    ]) {
      tester.binding.handleAppLifecycleStateChanged(state);
    }
    await tester.pump();
    expect(controller.resumeBlocked, isTrue);
    expect(find.text('Checking account access…'), findsOneWidget);
    pending.complete(null);
    await tester.pumpAndSettle();
    expect(controller.resumeBlocked, isFalse);
    expect(find.text('Cement 50 kg'), findsOneWidget);

    pending = Completer<http.Response?>();
    for (final state in [
      AppLifecycleState.inactive,
      AppLifecycleState.hidden,
      AppLifecycleState.paused,
      AppLifecycleState.hidden,
      AppLifecycleState.inactive,
      AppLifecycleState.resumed
    ]) {
      tester.binding.handleAppLifecycleStateChanged(state);
    }
    await tester.pump();
    pending.complete(http.Response(
      '{"error":{"code":"UNAVAILABLE"}}',
      503,
    ));
    await tester.pumpAndSettle();
    expect(controller.resumeBlocked, isTrue);
    expect(find.text('Retry connection'), findsOneWidget);
    pending = null;
    await tester.tap(find.text('Retry connection'));
    await tester.pumpAndSettle();
    expect(controller.resumeBlocked, isFalse);
    expect(find.text('Cement 50 kg'), findsOneWidget);
    expect(tester.state(find.byType(BuildToSupplierShell)), same(shell));
    expect(
        tester.widget<NavigationBar>(find.byType(NavigationBar)).selectedIndex,
        3);

    pending = Completer<http.Response?>();
    for (final state in [
      AppLifecycleState.inactive,
      AppLifecycleState.hidden,
      AppLifecycleState.paused,
      AppLifecycleState.hidden,
      AppLifecycleState.inactive,
      AppLifecycleState.resumed
    ]) {
      tester.binding.handleAppLifecycleStateChanged(state);
    }
    await tester.pump();
    pending.complete(http.Response(
      '{"data":{"id":"db-account","displayName":"Splyzo Verified","suppliers":[]}}',
      200,
    ));
    await tester.pumpAndSettle();
    expect(input, findsNothing);
    expect(find.text('Your account is ready'), findsOneWidget);
    expect(find.byType(BuildToSupplierShell), findsNothing);
    expect(controller.activeSupplier, isNull);
    expect(tester.takeException(), isNull);
  });

  testWidgets('temporary native session uncertainty retains the current tab',
      (tester) async {
    final clerk = UiClerk();
    final controller = makeController(clerk);
    addTearDown(() {
      controller.dispose();
      clerk.state.dispose();
    });
    await pumpPhone(tester, BuildToSupplierV21App(controller: controller),
        const Size(393, 852));
    await controller.authenticate();
    await tester.pumpAndSettle();
    await tester.tap(find.text('Products'));
    await tester.pumpAndSettle();
    final shell = tester.state(find.byType(BuildToSupplierShell));
    expect(
        tester.widget<NavigationBar>(find.byType(NavigationBar)).selectedIndex,
        2);
    clerk.state.value = const ClerkIdentity(ready: false, signedIn: false);
    await tester.pumpAndSettle();
    expect(controller.resumeBlocked, isTrue);
    expect(find.text('Retry connection'), findsOneWidget);
    expect(tester.state(find.byType(BuildToSupplierShell)), same(shell));
    await clerk.authenticate();
    await tester.pumpAndSettle();
    expect(controller.resumeBlocked, isFalse);
    expect(tester.state(find.byType(BuildToSupplierShell)), same(shell));
    expect(
        tester.widget<NavigationBar>(find.byType(NavigationBar)).selectedIndex,
        2);
    clerk.state.value = const ClerkIdentity(ready: true, signedIn: false);
    await tester.pumpAndSettle();
    expect(find.byType(BuildToSupplierShell), findsNothing);
    expect(find.text('Welcome to Splyzo Supplier'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('private overlays are disposed when a supplier signs out',
      (tester) async {
    final clerk = UiClerk();
    final controller = makeController(clerk);
    addTearDown(() {
      controller.dispose();
      clerk.state.dispose();
    });
    await pumpPhone(tester, BuildToSupplierV21App(controller: controller),
        const Size(393, 852));
    await controller.authenticate();
    await tester.pumpAndSettle();
    final context = tester.element(find.byType(BuildToSupplierShell));
    unawaited(showModalBottomSheet<void>(
        context: context,
        builder: (_) => const Text('PRIVATE SUPPLIER DOCUMENT')));
    await tester.pumpAndSettle();
    expect(find.text('PRIVATE SUPPLIER DOCUMENT'), findsOneWidget);
    await controller.signOut();
    await tester.pumpAndSettle();
    expect(find.text('PRIVATE SUPPLIER DOCUMENT'), findsNothing);
    expect(find.text('Welcome to Splyzo Supplier'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'cold start shows welcome immediately even if native Clerk is delayed',
    (tester) async {
      final delayed = Completer<void>();
      final clerk = UiClerk()..initializeOverride = () => delayed.future;
      final controller = makeController(clerk);
      addTearDown(() {
        if (!delayed.isCompleted) delayed.complete();
        controller.dispose();
        clerk.state.dispose();
      });
      await pumpPhone(
        tester,
        BuildToSupplierV21App(controller: controller),
        const Size(393, 852),
      );
      expect(find.text('Welcome to Splyzo Supplier'), findsOneWidget);
      expect(find.text('Sign in to my account'), findsOneWidget);
      expect(find.text('Create a new account'), findsOneWidget);
      expect(find.text('Verifying your supplier account'), findsNothing);
      delayed.complete();
      await tester.pumpAndSettle();
      expect(find.text('Welcome to Splyzo Supplier'), findsOneWidget);
    },
  );

  testWidgets('failed native initialization stays on recoverable welcome', (
    tester,
  ) async {
    var attempts = 0;
    final clerk = UiClerk()
      ..initializeOverride = () async {
        attempts++;
        if (attempts == 1) throw StateError('native SDK unavailable');
      };
    final controller = makeController(clerk);
    addTearDown(() {
      controller.dispose();
      clerk.state.dispose();
    });
    await pumpPhone(
      tester,
      BuildToSupplierV21App(controller: controller),
      const Size(360, 800),
    );
    expect(find.text('Welcome to Splyzo Supplier'), findsOneWidget);
    expect(find.text('Sign in to my account'), findsOneWidget);
    expect(find.text('Create a new account'), findsOneWidget);
    await tester.drag(find.byType(ListView).first, const Offset(0, -500));
    await tester.pumpAndSettle();
    expect(find.text('Retry connection'), findsOneWidget);
    await tester.ensureVisible(find.text('Retry connection'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Retry connection'));
    await tester.pumpAndSettle();
    expect(attempts, 2);
    expect(find.text('Retry connection'), findsNothing);
    expect(find.text('Welcome to Splyzo Supplier'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('checking membership offers cancel back to welcome', (
    tester,
  ) async {
    final delayedMe = Completer<http.Response>();
    final clerk = UiClerk();
    final controller = makeController(clerk, delayedMe: delayedMe);
    addTearDown(() {
      if (!delayedMe.isCompleted) {
        delayedMe.complete(http.Response('{"error":{"code":"UNKNOWN"}}', 500));
      }
      controller.dispose();
      clerk.state.dispose();
    });
    await pumpPhone(
      tester,
      BuildToSupplierV21App(controller: controller),
      const Size(393, 852),
    );
    await tester.tap(find.text('Sign in to my account'));
    await tester.pump();
    expect(find.text('Verifying your supplier account'), findsOneWidget);
    expect(find.text('Cancel and return to welcome'), findsOneWidget);
    await tester.tap(find.text('Cancel and return to welcome'));
    await tester.pumpAndSettle();
    expect(find.text('Welcome to Splyzo Supplier'), findsOneWidget);
    delayedMe.complete(http.Response('{"error":{"code":"UNKNOWN"}}', 500));
    await tester.pumpAndSettle();
    expect(find.text('Welcome to Splyzo Supplier'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'Splyzo Clerk sign-in leads to backend-authorized supplier shell',
    (tester) async {
      final clerk = UiClerk();
      final controller = makeController(clerk);
      addTearDown(() {
        controller.dispose();
        clerk.state.dispose();
      });
      await pumpPhone(
        tester,
        BuildToSupplierV21App(controller: controller),
        const Size(393, 852),
      );
      expect(find.text('Welcome to Splyzo Supplier'), findsOneWidget);
      await tester.tap(find.text('Sign in to my account'));
      await tester.pumpAndSettle();
      expect(find.text('Approved'), findsOneWidget);
      expect(find.text('Splyzo Verified'), findsOneWidget);
      expect(find.textContaining('Supplier • '), findsOneWidget);
      expect(find.text('Orders'), findsWidgets);
      expect(find.textContaining('₹'), findsNothing);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('multi-supplier selection is explicit and shows verified role', (
    tester,
  ) async {
    final clerk = UiClerk();
    final controller = makeController(clerk, multi: true);
    addTearDown(() {
      controller.dispose();
      clerk.state.dispose();
    });
    await pumpPhone(
      tester,
      BuildToSupplierV21App(controller: controller),
      const Size(393, 852),
    );
    await tester.tap(find.text('Sign in to my account'));
    await tester.pumpAndSettle();
    expect(find.text('Choose your supplier'), findsOneWidget);
    expect(find.text('Role: Shop owner'), findsOneWidget);
    expect(find.text('Role: Only viewing'), findsOneWidget);
    await tester.tap(find.text('Role: Only viewing'));
    await tester.pumpAndSettle();
    expect(find.text('Approved'), findsOneWidget);
    expect(find.textContaining('Only viewing'), findsWidgets);
    await tester.tap(find.byTooltip('Account actions'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Switch supplier'));
    await tester.pumpAndSettle();
    expect(find.text('Choose your supplier'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'Clerk status and empty supplier permission state stay readable',
    (tester) async {
      for (final size in [
        const Size(320, 800),
        const Size(360, 800),
        const Size(412, 915),
      ]) {
        final clerk = UiClerk();
        final controller = makeController(clerk);
        await pumpPhone(
          tester,
          BuildToSupplierV21App(controller: controller),
          size,
        );
        expect(find.text('Welcome to Splyzo Supplier'), findsOneWidget);
        expect(tester.takeException(), isNull, reason: 'overflow at $size');
        await tester.pumpWidget(const SizedBox.shrink());
        controller.dispose();
        clerk.state.dispose();
      }
    },
  );

  testWidgets('first screen is language picker when no saved code',
      (tester) async {
    SharedPreferences.setMockInitialValues({});
    final clerk = UiClerk();
    final controller = makeController(clerk);
    addTearDown(() {
      controller.dispose();
      clerk.state.dispose();
    });
    await pumpPhone(
        tester,
        BuildToSupplierV21App(controller: controller, promptForLanguage: true),
        const Size(393, 852));
    expect(find.byKey(const Key('first-launch-language-hi')), findsOneWidget);
    expect(find.text('Welcome to Splyzo Supplier'), findsNothing);
    await tester.tap(find.byKey(const Key('first-launch-language-hi')));
    await tester.pumpAndSettle();
    expect(find.text('Splyzo दुकानदार में स्वागत है'), findsOneWidget);
    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getString('splyzo_supplier_language'), 'hi');
  });

  testWidgets('saved hi skips picker; corrupt code shows picker',
      (tester) async {
    SharedPreferences.setMockInitialValues({'splyzo_supplier_language': 'hi'});
    final clerk = UiClerk();
    final controller = makeController(clerk);
    addTearDown(() {
      controller.dispose();
      clerk.state.dispose();
    });
    await pumpPhone(
        tester,
        BuildToSupplierV21App(controller: controller, promptForLanguage: true),
        const Size(393, 852));
    expect(find.byKey(const Key('first-launch-language-hi')), findsNothing);
    expect(find.text('Splyzo दुकानदार में स्वागत है'), findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
    SharedPreferences.setMockInitialValues(
        {'splyzo_supplier_language': 'xx-corrupt'});
    await pumpPhone(
        tester,
        BuildToSupplierV21App(controller: controller, promptForLanguage: true),
        const Size(393, 852));
    expect(find.byKey(const Key('first-launch-language-en')), findsOneWidget);
  });
}
