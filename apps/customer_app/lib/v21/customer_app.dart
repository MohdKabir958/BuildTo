import 'dart:async';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:splyzo_ui/splyzo_ui.dart';
import 'package:flutter/foundation.dart';
import 'package:kraveo_ui/kraveo_ui.dart' show GrozoAuthConfig;
import 'package:shared_preferences/shared_preferences.dart';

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
        color: SplyzoColors.mintSoft,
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
              semanticLabel:
                  SplyzoLanguageScope.of(context).splyzoBuildingNeedsJustNearby,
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
    this.promptForLanguage,
    this.languageSaver,
  });
  final CustomerSession? session;
  final bool? promptForLocation;
  final bool? showLaunchArtwork;

  /// First-launch language picker. Defaults on for the real app
  /// (no injected session), matching [promptForLocation].
  final bool? promptForLanguage;

  /// Injectable for tests; defaults to SharedPreferences persistence.
  final SerializedLanguageSaver? languageSaver;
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
  SplyzoLanguage language = SplyzoLanguage.english;
  String? languageError;
  bool languageReady = false;
  bool needsLanguagePicker = false;
  bool _languageChosen = false;
  int _languageGeneration = 0;

  /// Last language confirmed persisted. Save failures revert here, not
  /// to an optimistic pick that may itself have failed to save (so a
  /// double-pick double-fail returns to the saved language).
  SplyzoLanguage _savedLanguage = SplyzoLanguage.english;
  SplyzoLanguage? _failedLanguage;
  late final SerializedLanguageSaver _languageSaver = widget.languageSaver ??
      SerializedLanguageSaver((next) async {
        final prefs = await SharedPreferences.getInstance();
        final saved = await prefs.setString(
          'splyzo_customer_language',
          next.code,
        );
        if (!saved) throw StateError('language save returned false');
      });
  bool get _pickerEnabled =>
      widget.promptForLanguage ?? (widget.session == null);

  Future<void> loadLanguage() async {
    final generation = _languageGeneration;
    try {
      final prefs = await SharedPreferences.getInstance();
      final saved = prefs.getString('splyzo_customer_language');
      if (!mounted || generation != _languageGeneration) return;
      // Race guard: a slow load must never overwrite a language the user
      // already picked (e.g. in Profile) while it was in flight, which
      // also left the inbox/home briefly in the wrong language.
      if (_languageChosen) {
        setState(() => languageReady = true);
        return;
      }
      final valid = SplyzoLanguage.values.any((l) => l.code == saved);
      setState(() {
        languageReady = true;
        if (valid) {
          language = SplyzoLanguage.fromCode(saved);
          _savedLanguage = language;
          needsLanguagePicker = false;
        } else {
          // First launch (or a corrupt saved value): ask, don't silently
          // default to English for a Hindi/Hinglish user.
          needsLanguagePicker = _pickerEnabled;
        }
      });
    } catch (_) {
      if (mounted && generation == _languageGeneration) {
        setState(() {
          languageReady = true;
          needsLanguagePicker = _pickerEnabled && !_languageChosen;
          languageError = const SplyzoStrings(
            SplyzoLanguage.english,
          ).languageLoadFailed;
        });
      }
    }
  }

  Future<void> setLanguage(SplyzoLanguage next) async {
    final wasPicker = needsLanguagePicker;
    final generation = ++_languageGeneration;
    _languageChosen = true;
    setState(() {
      language = next;
      languageError = null;
      _failedLanguage = null;
      languageReady = true;
      needsLanguagePicker = false;
    });
    try {
      // Serialized: a slow earlier save cannot overwrite this choice.
      await _languageSaver.save(next);
      _savedLanguage = next;
    } catch (_) {
      // A newer choice wins: never revert over it.
      if (mounted && generation == _languageGeneration) {
        setState(() {
          language = _savedLanguage;
          // First-launch failure keeps the picker open for retry.
          needsLanguagePicker = wasPicker;
          _failedLanguage = next;
          languageError = SplyzoStrings(next).languageSaveFailed;
        });
      }
    }
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    unawaited(loadLanguage());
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
            throw const CustomerProblem.of(
              CustomerProblemKind.thisBuildIsNotConfiguredForProduction,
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
      setupError = SplyzoLanguageScope.stringsOf(
        context,
      ).secureCustomerServicesNotConfigured;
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
              notice(c, context.splyzo.signInToSaveYourDeliveryAddress);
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
        // Only wait for the language load when the picker can appear;
        // otherwise a slow/failed prefs read must not block location.
        (languageReady || !_pickerEnabled) &&
        !needsLanguagePicker &&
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
                  SplyzoLanguageScope.of(context).letSGetConnected,
                  setupError ??
                      SplyzoLanguageScope.of(context)
                          .pleaseCheckAppConfiguration,
                ),
              ),
            )
          : CustomerShell(
              key: ValueKey(epoch),
              onChooseLocation: enabled ? chooseDeliveryLocation : null,
            ),
    );
    final scoped = SplyzoLanguageScope(
      language: language,
      onLanguageChanged: setLanguage,
      child: needsLanguagePicker && !showLaunchArtwork
          ? Stack(
              children: [
                app,
                Positioned.fill(
                  child: _LanguagePicker(
                    onPick: setLanguage,
                    error: languageError,
                    onRetry: _failedLanguage == null
                        ? null
                        : () => setLanguage(_failedLanguage!),
                  ),
                ),
              ],
            )
          : languageError == null
              ? app
              : Stack(
                  children: [
                    app,
                    Positioned(
                      left: 16,
                      right: 16,
                      bottom: 84,
                      child: Material(
                        color: SplyzoColors.dangerTint,
                        borderRadius: BorderRadius.circular(12),
                        child: Padding(
                          padding: const EdgeInsets.all(12),
                          child: Row(
                            children: [
                              Expanded(
                                child: Text(
                                  languageError!,
                                  style: const TextStyle(
                                    color: SplyzoColors.danger,
                                  ),
                                ),
                              ),
                              if (_failedLanguage != null)
                                TextButton(
                                  key: const Key('language-save-retry'),
                                  onPressed: () =>
                                      setLanguage(_failedLanguage!),
                                  child: Text(SplyzoStrings(language).retry),
                                ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
    );
    // The picker/error Stack sits outside MaterialApp, so it needs an
    // explicit Directionality at the app root.
    final directed = Directionality(
      textDirection: TextDirection.ltr,
      child: scoped,
    );
    return session == null
        ? directed
        : CustomerScope(session: session!, child: directed);
  }
}

/// First-launch language picker: big, simple choices in each language's
/// own script so a non-English user can recognise theirs in 5 seconds.
class _LanguagePicker extends StatelessWidget {
  const _LanguagePicker({required this.onPick, this.error, this.onRetry});
  final ValueChanged<SplyzoLanguage> onPick;
  final String? error;
  final VoidCallback? onRetry;

  @override
  Widget build(BuildContext context) => Directionality(
        textDirection: TextDirection.ltr,
        child: Material(
          color: Colors.white,
          child: SafeArea(
            child: Center(
              child: SingleChildScrollView(
                padding: const EdgeInsets.all(24),
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 420),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      const Text(
                        SplyzoStrings.chooseLanguageAllLanguages,
                        textAlign: TextAlign.center,
                        style: TextStyle(
                            fontSize: 24, fontWeight: FontWeight.w800),
                      ),
                      if (error != null) ...[
                        const SizedBox(height: 16),
                        Semantics(
                          liveRegion: true,
                          child: Text(
                            error!,
                            textAlign: TextAlign.center,
                            style: const TextStyle(color: SplyzoColors.danger),
                          ),
                        ),
                        if (onRetry != null)
                          TextButton(
                            key: const Key('language-picker-retry'),
                            onPressed: onRetry,
                            child: const Text(SplyzoStrings.retryAllLanguages),
                          ),
                      ],
                      const SizedBox(height: 24),
                      for (final lang in SplyzoLanguage.values) ...[
                        Semantics(
                          button: true,
                          label: lang.label,
                          child: OutlinedButton(
                            key: Key('first-launch-language-${lang.code}'),
                            onPressed: () => onPick(lang),
                            style: OutlinedButton.styleFrom(
                              minimumSize: const Size(48, 60),
                              textStyle: const TextStyle(
                                fontSize: 18,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                            child: Text(lang.label),
                          ),
                        ),
                        const SizedBox(height: 12),
                      ],
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      );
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
              height: 67,
              padding: const EdgeInsets.only(top: 7, bottom: 2),
              decoration: const BoxDecoration(
                color: Colors.white,
                border: Border(top: BorderSide(color: SplyzoColors.mintSoft)),
                boxShadow: [
                  BoxShadow(
                    color: SplyzoColors.shadow,
                    blurRadius: 9,
                    offset: Offset(0, -3),
                  ),
                ],
              ),
              child: Row(
                children: [
                  _referenceTab(
                    0,
                    Icons.home_outlined,
                    Icons.home_rounded,
                    SplyzoLanguageScope.of(c).home,
                  ),
                  _referenceTab(
                    1,
                    Icons.grid_view_outlined,
                    Icons.grid_view_rounded,
                    SplyzoLanguageScope.of(c).categories,
                  ),
                  _referenceTab(
                    2,
                    Icons.shopping_cart_outlined,
                    Icons.shopping_cart_rounded,
                    SplyzoLanguageScope.of(c).cart,
                  ),
                  _referenceTab(
                    3,
                    Icons.storefront_outlined,
                    Icons.storefront_rounded,
                    SplyzoLanguageScope.of(c).orders,
                  ),
                  _referenceTab(
                    4,
                    Icons.person_outline_rounded,
                    Icons.person_rounded,
                    SplyzoLanguageScope.of(c).customerProfile,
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
    final color =
        chosen ? SplyzoReferenceColors.orange : SplyzoReferenceColors.navy;
    return Expanded(
      child: Semantics(
        selected: chosen,
        button: true,
        label: label,
        child: InkWell(
          onTap: () => setState(() => tab = index),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(chosen ? selectedIcon : idleIcon, color: color, size: 24),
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
              const SizedBox(height: 3),
              Container(
                height: 2.5,
                width: 42,
                decoration: BoxDecoration(
                  color: chosen
                      ? SplyzoReferenceColors.orange
                      : Colors.transparent,
                  borderRadius: BorderRadius.circular(4),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
