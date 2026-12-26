import 'dart:async';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/foundation.dart';
import 'package:kraveo_ui/kraveo_ui.dart' show GrozoAuthConfig;

import 'customer_api.dart';
import 'customer_session.dart';
import 'customer_design.dart';
import 'customer_catalog.dart';
import 'customer_reference_home.dart';
import 'customer_checkout.dart';
import 'customer_orders.dart';
import 'customer_workspace.dart';
import 'customer_location.dart';

/// Preserve the original launch artwork without cropping the logo or tagline.
/// A blurred full-bleed extension fills aspect-ratio differences.
class SplyzoLaunchArtwork extends StatelessWidget {
  const SplyzoLaunchArtwork({super.key, required this.onPainted});
  final VoidCallback onPainted;
  static const asset = 'assets/images/splyzo_launch.webp';
  @override
  Widget build(BuildContext context) => Material(
        color: zapSurface,
        child: Stack(
          fit: StackFit.expand,
          children: [
            ClipRect(
              child: ImageFiltered(
                imageFilter: ui.ImageFilter.blur(sigmaX: 28, sigmaY: 28),
                child: Image.asset(
                  asset,
                  fit: BoxFit.cover,
                  excludeFromSemantics: true,
                  errorBuilder: (_, __, ___) => const SizedBox.expand(),
                ),
              ),
            ),
            Image.asset(
              asset,
              key: const Key('splyzo-launch-artwork'),
              fit: BoxFit.contain,
              frameBuilder: (context, child, frame, synchronous) {
                if (synchronous || frame != null) {
                  onPainted();
                  return child;
                }
                return Center(
                  child: Image.asset(
                    'assets/images/splyzo_appbar_logo.webp',
                    width: 180,
                    fit: BoxFit.contain,
                  ),
                );
              },
              errorBuilder: (context, error, stack) {
                onPainted();
                return const Center(child: Text('Splyzo'));
              },
              semanticLabel: 'Splyzo — Your building needs, just nearby.',
            ),
          ],
        ),
      );
}

class SplyzoCustomerApp extends StatefulWidget {
  const SplyzoCustomerApp({
    super.key,
    this.session,
    this.promptForLocation,
    this.showLaunchArtwork,
  });
  final CustomerSession? session;
  final bool? promptForLocation;
  final bool? showLaunchArtwork;
  @override
  State<SplyzoCustomerApp> createState() => _SplyzoCustomerAppState();
}

class _SplyzoCustomerAppState extends State<SplyzoCustomerApp>
    with WidgetsBindingObserver {
  CustomerSession? session;
  String? setupError;
  int epoch = 0;
  bool showLaunchArtwork = false;
  bool launchArtworkPaintScheduled = false;
  Timer? launchTimer;
  bool startupReady = false;
  bool initialLocationRequested = false;
  bool locationFlowActive = false;
  GlobalKey<NavigatorState> nav = GlobalKey<NavigatorState>();
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    showLaunchArtwork = widget.showLaunchArtwork ?? widget.session == null;
    try {
      if (widget.session != null) {
        session = widget.session;
      } else {
        const configured = String.fromEnvironment(
          'BUILDTO_V21_API_BASE_URL',
          defaultValue:
              kReleaseMode ? '' : 'https://buildto-v21-staging.onrender.com',
        );
        final origin = CustomerApi.parseOrigin(configured);
        if (kReleaseMode) {
          const trusted = String.fromEnvironment(
            'BUILDTO_V21_PRODUCTION_API_HOST',
          );
          if (GrozoAuthConfig.mode != 'clerk' ||
              trusted.isEmpty ||
              trusted != origin.host ||
              origin.host.contains('staging') ||
              origin.host == 'localhost' ||
              RegExp(r'^\d+\.').hasMatch(origin.host) ||
              [
                '.test',
                '.local',
                '.invalid',
                '.example',
              ].any(origin.host.endsWith)) {
            throw const CustomerProblem(
              'This build is not configured for production.',
            );
          }
        }
        final auth = NativeCustomerIdentity();
        session = CustomerSession(
          api: CustomerApi(
            origin: origin,
            token: auth.token,
            refreshToken: () => auth.token(forceRefresh: true),
          ),
          auth: auth,
        );
      }
      session!.addListener(changed);
      unawaited(
        session!.start().whenComplete(() {
          if (mounted) setState(() => startupReady = true);
        }),
      );
    } catch (_) {
      setupError =
          'Secure customer services are not configured for this build.';
    }
  }

  void launchArtworkPainted() {
    if (launchArtworkPaintScheduled) return;
    launchArtworkPaintScheduled = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      // Start the minimum display period only after the artwork has painted.
      // Session restoration continues in parallel, even on a slow network.
      launchTimer = Timer(const Duration(seconds: 2), () {
        if (mounted) setState(() => showLaunchArtwork = false);
      });
    });
  }

  void changed() {
    if (!mounted) return;
    if (epoch != session!.epoch) {
      setState(() {
        epoch = session!.epoch;
        nav = GlobalKey<NavigatorState>();
      });
    }
    final intent = session!.takeResumeOffer();
    if (intent != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted ||
            session?.signedIn != true ||
            session?.epoch != intent.epoch) {
          return;
        }
        nav.currentState?.push(
          MaterialPageRoute(
            builder: (_) => ProductPage(
              {'id': intent.productId, 'name': intent.name},
              initialOfferId: intent.offerId,
              initialQuantity: intent.quantity,
            ),
          ),
        );
      });
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed && session?.signedIn == true) {
      unawaited(session!.restore());
    }
  }

  @override
  void dispose() {
    launchTimer?.cancel();
    WidgetsBinding.instance.removeObserver(this);
    session?.removeListener(changed);
    if (widget.session == null) session?.dispose();
    super.dispose();
  }

  Future<void> chooseDeliveryLocation() async {
    final scope = session;
    final navigator = nav.currentState;
    if (scope == null || navigator?.overlay == null || locationFlowActive) {
      return;
    }
    locationFlowActive = true;
    final originalEpoch = scope.epoch;
    try {
      final choice = await showDialog<DeliveryLocationChoice>(
        context: navigator!.overlay!.context,
        barrierDismissible: false,
        builder: (_) =>
            DeliveryLocationDialog(api: scope.api, signedIn: scope.signedIn),
      );
      if (!mounted || choice == null || scope.epoch != originalEpoch) return;
      if (choice.savedAddresses) {
        await nav.currentState?.push<void>(
          MaterialPageRoute(
            builder: (_) => const AddressesPage(returnOnSelection: true),
          ),
        );
        return;
      }
      final draft = choice.draft;
      if (draft == null) return;
      if (!scope.signedIn) {
        try {
          await scope.signIn();
        } catch (_) {
          if (mounted) {
            final c = nav.currentState?.overlay?.context;
            if (c != null && c.mounted) {
              notice(c, 'Sign in to save your delivery address.');
            }
          }
          return;
        }
      }
      if (!mounted || !scope.signedIn) return;
      // Authentication deliberately replaces the old navigator. Only this
      // explicitly confirmed, unsaved location draft crosses sign-in.
      final confirmedEpoch = scope.epoch;
      await WidgetsBinding.instance.endOfFrame;
      if (!mounted || !scope.signedIn || scope.epoch != confirmedEpoch) {
        return;
      }
      final currentNav = nav.currentState;
      if (currentNav == null) return;
      await currentNav.push<void>(
        MaterialPageRoute(
          builder: (_) => AddressEditor(initialLocation: draft),
        ),
      );
    } finally {
      locationFlowActive = false;
    }
  }

  @override
  Widget build(BuildContext context) {
    final enabled = widget.promptForLocation ?? (widget.session == null);
    if (enabled &&
        startupReady &&
        !showLaunchArtwork &&
        !initialLocationRequested &&
        session != null) {
      initialLocationRequested = true;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && session?.address == null && session?.busy != true) {
          unawaited(chooseDeliveryLocation());
        }
      });
    }
    final app = MaterialApp(
      title: 'Splyzo',
      theme: customerTheme(),
      debugShowCheckedModeBanner: false,
      navigatorKey: nav,
      builder: (context, child) => Stack(
        fit: StackFit.expand,
        children: [
          ExcludeSemantics(
            excluding: showLaunchArtwork,
            child: ExcludeFocus(
              excluding: showLaunchArtwork,
              child: AbsorbPointer(
                absorbing: showLaunchArtwork,
                child: child ?? const SizedBox.shrink(),
              ),
            ),
          ),
          // Keep the original full artwork visible briefly after its first frame.
          // Location prompts remain gated until the overlay is dismissed.
          IgnorePointer(
            ignoring: !showLaunchArtwork,
            child: ExcludeSemantics(
              excluding: !showLaunchArtwork,
              child: AnimatedSwitcher(
                duration: MediaQuery.disableAnimationsOf(context)
                    ? Duration.zero
                    : const Duration(milliseconds: 180),
                layoutBuilder: (current, previous) => Stack(
                  fit: StackFit.expand,
                  children: [...previous, if (current != null) current],
                ),
                child: showLaunchArtwork
                    ? SplyzoLaunchArtwork(
                        key: const ValueKey('launch'),
                        onPainted: launchArtworkPainted,
                      )
                    : const SizedBox.expand(key: ValueKey('ready')),
              ),
            ),
          ),
        ],
      ),
      home: session == null
          ? Scaffold(
              body: SafeArea(
                child: EmptyState(
                  'Let’s get connected',
                  setupError ?? 'Please check the app configuration.',
                ),
              ),
            )
          : CustomerShell(
              key: ValueKey(epoch),
              onChooseLocation: enabled ? chooseDeliveryLocation : null,
            ),
    );
    return session == null ? app : CustomerScope(session: session!, child: app);
  }
}

class CustomerShell extends StatefulWidget {
  const CustomerShell({super.key, this.onChooseLocation});
  final Future<void> Function()? onChooseLocation;
  @override
  State<CustomerShell> createState() => _CustomerShellState();
}

class _CustomerShellState extends State<CustomerShell> {
  int tab = 0;
  @override
  Widget build(BuildContext c) => PopScope<Object?>(
        // The category browser owns its own in-page back navigation.
        canPop: tab == 0 || tab == 1,
        onPopInvokedWithResult: (didPop, _) {
          if (!didPop && tab != 0 && tab != 1) {
            setState(() => tab = 0);
          }
        },
        child: Scaffold(
          body: SafeArea(
            bottom: false,
            child: KeyedSubtree(
              key: ValueKey(tab),
              child: [
                SplyzoReferenceHome(onChooseLocation: widget.onChooseLocation),
                CustomerCategoryBrowser(onExit: () => setState(() => tab = 0)),
                CartPage(
                    embedded: true, onBrowse: () => setState(() => tab = 0)),
                const OrdersPage(),
                const ProfilePage(),
              ][tab],
            ),
          ),
          bottomNavigationBar: SafeArea(
            top: false,
            child: Container(
              height: 66,
              padding: const EdgeInsets.fromLTRB(8, 6, 8, 4),
              decoration: const BoxDecoration(
                color: Colors.white,
                border: Border(top: BorderSide(color: line)),
                boxShadow: [
                  BoxShadow(
                    color: Color(0x14071B4C),
                    blurRadius: 12,
                    offset: Offset(0, -3),
                  ),
                ],
              ),
              child: Row(
                children: [
                  _referenceTab(
                      0, Icons.home_outlined, Icons.home_rounded, 'Home'),
                  _referenceTab(
                    1,
                    Icons.grid_view_outlined,
                    Icons.grid_view_rounded,
                    'Categories',
                  ),
                  _referenceTab(
                    2,
                    Icons.shopping_cart_outlined,
                    Icons.shopping_cart_rounded,
                    'Cart',
                  ),
                  _referenceTab(
                    3,
                    Icons.storefront_outlined,
                    Icons.storefront_rounded,
                    'Orders',
                  ),
                  _referenceTab(
                    4,
                    Icons.person_outline_rounded,
                    Icons.person_rounded,
                    'Profile',
                  ),
                ],
              ),
            ),
          ),
        ),
      );
  Widget _referenceTab(
    int index,
    IconData idleIcon,
    IconData selectedIcon,
    String label,
  ) {
    final chosen = tab == index;
    final color = chosen ? ink : muted;
    return Expanded(
      child: Semantics(
        selected: chosen,
        button: true,
        label: label,
        child: InkWell(
          onTap: () => setState(() => tab = index),
          borderRadius: BorderRadius.circular(16),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              AnimatedContainer(
                duration: const Duration(milliseconds: 160),
                padding: const EdgeInsets.symmetric(
                  horizontal: 18,
                  vertical: 3,
                ),
                decoration: BoxDecoration(
                  color: chosen ? zapYellow : Colors.transparent,
                  borderRadius: BorderRadius.circular(999),
                ),
                child: Icon(
                  chosen ? selectedIcon : idleIcon,
                  color: color,
                  size: 24,
                ),
              ),
              const SizedBox(height: 2),
              Text(
                label,
                maxLines: 1,
                style: TextStyle(
                  fontSize: 10.5,
                  fontWeight: chosen ? FontWeight.w800 : FontWeight.w500,
                  color: color,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
