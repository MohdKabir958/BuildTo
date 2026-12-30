import 'dart:async';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter/foundation.dart';
import 'package:kraveo_ui/kraveo_ui.dart' show ClerkIdentity;
import 'package:splyzo_ui/splyzo_ui.dart';
import '../api/supplier_v21_api.dart';
import '../api/supplier_v21_models.dart';
import 'supplier_clerk_port.dart';
import '../onboarding/supplier_applications_api.dart';
import '../dashboard/supplier_dashboard_repository.dart';
import '../catalog/supplier_catalog_repository.dart';
import '../inventory/supplier_inventory_repository.dart';
import '../delivery/supplier_delivery_repository.dart';
import '../rfq/supplier_rfq_repository.dart';
import '../orders/supplier_orders_repository.dart';
import '../shipments/supplier_shipments_repository.dart';
import '../care/supplier_care_repository.dart';
import '../finance/supplier_finance_repository.dart';
import '../notifications/supplier_notifications.dart';

/// Auth notices stored as kinds so they render in the chosen language
/// at display time (the controller has no BuildContext). [notice] and
/// [resumeFailure] keep English for tests/logs.
enum SupplierAuthNotice {
  clerkCouldNotConnectCheckYourInternet,
  checkingYourSignInYourUnsavedChanges,
  clerkReturnedIncompleteAccountSession,
  backendReturnedInvalidSupplierAccessRecord,
  couldNotVerifyYourSupplierAccountPlease,
  couldNotVerifyAccessYourUnsavedChanges,
  thisSupplierDoesNotBelongToYour,
  supplierPermissionsChangedRefreshYourAccount,
  couldNotVerifyThisSupplierPleaseRetry,
  signInWasCancelled,
  clerkSignInCouldNotOpenCheck,
  signedOutLocallyRemoteRevocationWasNot,
  accessIsHiddenHereNativeSignOut,
  yourSessionExpiredSignInAgain,
  thisAccountDoesNotCurrentlyHaveAccess,
  splyzoIsNotConfiguredForThisBuild,
  secureAccountVerificationIsUnavailablePleaseRetry,
}

extension SupplierAuthNoticeText on SupplierAuthNotice {
  String localized(SplyzoStrings strings) => switch (this) {
        SupplierAuthNotice.clerkCouldNotConnectCheckYourInternet =>
          strings.clerkCouldNotConnectCheckYourInternet,
        SupplierAuthNotice.checkingYourSignInYourUnsavedChanges =>
          strings.checkingYourSignInYourUnsavedChanges,
        SupplierAuthNotice.clerkReturnedIncompleteAccountSession =>
          strings.clerkReturnedIncompleteAccountSession,
        SupplierAuthNotice.backendReturnedInvalidSupplierAccessRecord =>
          strings.backendReturnedInvalidSupplierAccessRecord,
        SupplierAuthNotice.couldNotVerifyYourSupplierAccountPlease =>
          strings.couldNotVerifyYourSupplierAccountPlease,
        SupplierAuthNotice.couldNotVerifyAccessYourUnsavedChanges =>
          strings.couldNotVerifyAccessYourUnsavedChanges,
        SupplierAuthNotice.thisSupplierDoesNotBelongToYour =>
          strings.thisSupplierDoesNotBelongToYour,
        SupplierAuthNotice.supplierPermissionsChangedRefreshYourAccount =>
          strings.supplierPermissionsChangedRefreshYourAccount,
        SupplierAuthNotice.couldNotVerifyThisSupplierPleaseRetry =>
          strings.couldNotVerifyThisSupplierPleaseRetry,
        SupplierAuthNotice.signInWasCancelled => strings.signInWasCancelled,
        SupplierAuthNotice.clerkSignInCouldNotOpenCheck =>
          strings.clerkSignInCouldNotOpenCheck,
        SupplierAuthNotice.signedOutLocallyRemoteRevocationWasNot =>
          strings.signedOutLocallyRemoteRevocationWasNot,
        SupplierAuthNotice.accessIsHiddenHereNativeSignOut =>
          strings.accessIsHiddenHereNativeSignOut,
        SupplierAuthNotice.yourSessionExpiredSignInAgain =>
          strings.yourSessionExpiredSignInAgain,
        SupplierAuthNotice.thisAccountDoesNotCurrentlyHaveAccess =>
          strings.thisAccountDoesNotCurrentlyHaveAccess,
        SupplierAuthNotice.splyzoIsNotConfiguredForThisBuild =>
          strings.splyzoIsNotConfiguredForThisBuild,
        SupplierAuthNotice.secureAccountVerificationIsUnavailablePleaseRetry =>
          strings.secureAccountVerificationIsUnavailablePleaseRetry,
      };
  String get english => localized(const SplyzoStrings(SplyzoLanguage.english));
}

enum SupplierAccessStage {
  starting,
  signedOut,
  checking,
  chooseSupplier,
  authorized,
  noSupplier,
  accessDenied,
  sessionExpired,
  unavailable,
  misconfigured,
}

/// Server memberships are the sole source of business access. Identity changes,
/// explicit re-selection and full refresh discard the old business scope.
/// Routine resume checks block the mounted UI without discarding drafts.
/// Stale requests from prior sessions are discarded.
class SupplierAuthController extends ChangeNotifier {
  SupplierAuthController({
    required SupplierClerkPort clerk,
    required SupplierV21Api api,
  })  : _clerk = clerk,
        _api = api {
    _clerk.identity.addListener(_onNativeIdentity);
  }

  final SupplierClerkPort _clerk;
  final SupplierV21Api _api;
  SupplierAccessStage _stage = SupplierAccessStage.signedOut;
  SupplierV21Identity? _account;
  SupplierV21Membership? _activeSupplier;
  String? _fingerprint;
  String? _selectedId;
  SupplierAuthNotice? _notice;
  int _generation = 0;
  bool _started = false;
  bool _disposed = false;
  bool _locallyBlocked = false;
  bool _busy = false;
  bool _resumeChecking = false;
  bool _nativeIdentityPending = false;
  bool _nativeProbe = false;
  SupplierAuthNotice? _resumeFailure;

  bool get resumeChecking => _resumeChecking;
  String? get resumeFailure => _resumeFailure?.english;
  SupplierAuthNotice? get resumeFailureKind => _resumeFailure;
  bool get resumeBlocked =>
      _nativeIdentityPending || _resumeChecking || _resumeFailure != null;

  SupplierAccessStage get stage => _stage;
  SupplierV21Identity? get account => _account;
  SupplierV21Membership? get activeSupplier => _activeSupplier;
  String? get notice => _notice?.english;
  SupplierAuthNotice? get noticeKind => _notice;
  bool get busy => _busy;
  String? get signedInEmail => _clerk.identity.value.email;

  /// Invalidates open onboarding screens across session and account changes.
  String? get sessionKey => _fingerprint;

  /// Reuses the token-injecting V2.1 client; applicants do not need active
  /// supplier membership to manage their own pending application.
  late final SupplierApplicationsApi applications = SupplierApplicationsApi(
    _api,
  );

  /// One shared request boundary for the approved supplier's S04 overview.
  late final SupplierDashboardRepository dashboardRepository =
      SupplierDashboardRepository(_api);

  /// Native Clerk-backed V2.1 catalog boundary, never legacy vendor API.
  late final SupplierCatalogRepository catalogRepository =
      SupplierCatalogRepository(_api);

  late final SupplierInventoryRepository inventoryRepository =
      SupplierInventoryRepository(_api);

  late final SupplierDeliveryRepository deliveryRepository =
      SupplierDeliveryRepository(
    _api,
    pendingStore: AvailabilityPendingStore(
      const FlutterSecureStorage(),
      () {
        final actor = _clerk.identity.value.userId;
        return _fingerprint == null || actor == null
            ? null
            : '${_api.origin.origin}|$actor';
      },
    ),
  );

  late final SupplierRfqRepository rfqRepository = SupplierRfqRepository(_api);

  late final SupplierOrdersRepository ordersRepository =
      SupplierOrdersRepository(_api);

  late final SupplierShipmentsRepository shipmentsRepository =
      SupplierShipmentsRepository(_api);

  late final SupplierCareRepository careRepository = SupplierCareRepository(
    _api,
  );

  late final SupplierFinanceRepository financeRepository =
      SupplierFinanceRepository(_api);

  late final SupplierNotificationsRepository notificationsRepository =
      SupplierNotificationsRepository(_api);

  bool _current(int generation, String? fingerprint) =>
      !_disposed &&
      !_locallyBlocked &&
      generation == _generation &&
      fingerprint != null &&
      _fingerprint == fingerprint;

  void _publish() {
    if (!_disposed) notifyListeners();
  }

  void _clear(SupplierAccessStage stage) {
    _generation++;
    _resumeChecking = false;
    _nativeIdentityPending = false;
    _resumeFailure = null;
    _account = null;
    _activeSupplier = null;
    _selectedId = null;
    _stage = stage;
    _publish();
  }

  /// Present the signed-out welcome screen immediately. Clerk may be waiting
  /// on the network for up to 20 seconds: a cold start must never trap a new
  /// supplier behind an unskippable verification or configuration screen.
  /// A persisted signed-in session still goes through /me and /access checks.
  Future<void> start() async {
    if (_started || _disposed) return;
    _started = true;
    _stage = SupplierAccessStage.signedOut;
    _publish();
    await retryClerkInitialization(silent: true);
  }

  /// Safe to retry after the native SDK becomes reachable. A failed initial
  /// connection is not an authorization failure and must leave both Sign in
  /// and Create account accessible.
  Future<void> retryClerkInitialization({bool silent = false}) async {
    if (_disposed || _fingerprint != null || _busy && !silent) return;
    if (!silent) {
      _busy = true;
      _notice = null;
      _publish();
    }
    try {
      await _clerk.initialize();
      if (!_disposed) _onNativeIdentity();
    } catch (_) {
      if (_disposed || _fingerprint != null || silent && _busy) return;
      _stage = SupplierAccessStage.signedOut;
      _notice = SupplierAuthNotice.clerkCouldNotConnectCheckYourInternet;
    } finally {
      if (!silent) _busy = false;
      _publish();
    }
  }

  bool get _hasMountedAccount =>
      _fingerprint != null &&
      (_stage == SupplierAccessStage.authorized ||
          _stage == SupplierAccessStage.noSupplier);

  static bool _nativeUncertain(ClerkIdentity state) =>
      !state.ready || (!state.signedIn && state.sessionId != null);

  void _holdForNativeIdentity() {
    if (_nativeIdentityPending) return;
    // Discard responses from checks started before the SDK changed state.
    // Retain the draft, but block its display and interaction.
    _generation++;
    _nativeIdentityPending = true;
    _resumeChecking = false;
    _resumeFailure = SupplierAuthNotice.checkingYourSignInYourUnsavedChanges;
    _publish();
  }

  void _onNativeIdentity() {
    if (!_started || _disposed || _locallyBlocked) return;
    final state = _clerk.identity.value;
    if (_hasMountedAccount && _nativeUncertain(state)) {
      _holdForNativeIdentity();
      return;
    }
    if (!state.signedIn) {
      if (_fingerprint != null || _stage != SupplierAccessStage.signedOut) {
        _fingerprint = null;
        _notice = null;
        _clear(SupplierAccessStage.signedOut);
      }
      return;
    }
    if (!_validNativeIdentity(state)) {
      _fingerprint = null;
      _notice = SupplierAuthNotice.clerkReturnedIncompleteAccountSession;
      _clear(SupplierAccessStage.sessionExpired);
      return;
    }
    final next = [state.userId, state.sessionId].join('|');
    if (next == _fingerprint) {
      if (_nativeIdentityPending) {
        _nativeIdentityPending = false;
        unawaited(revalidateOnResume());
      }
      return;
    }
    _fingerprint = next;
    _notice = null;
    _clear(SupplierAccessStage.checking);
    unawaited(refresh());
  }

  static bool _validNativeIdentity(ClerkIdentity identity) =>
      identity.ready &&
      identity.signedIn &&
      RegExp(r'^user_[A-Za-z0-9]{6,150}$').hasMatch(identity.userId ?? '') &&
      RegExp(r'^sess_[A-Za-z0-9]{6,150}$').hasMatch(identity.sessionId ?? '');

  // The signed Clerk webhook can briefly lag behind sign-up.
  Future<SupplierV21Response> _loadAccountAfterClerkSync(
    int generation,
    String? fingerprint,
  ) async {
    for (var attempt = 0; attempt < 3; attempt++) {
      if (!_current(generation, fingerprint)) {
        throw StateError('Account changed during verification');
      }
      try {
        return await _api.get('/api/v2/me');
      } on SupplierV21Exception catch (error) {
        if (error.code != 'PROFILE_NOT_PROVISIONED' ||
            attempt == 2 ||
            !_current(generation, fingerprint)) {
          rethrow;
        }
        await Future<void>.delayed(Duration(milliseconds: 400 * (attempt + 1)));
      }
    }
    throw StateError('Profile verification did not complete');
  }

  /// Revalidates /me and supplier-specific /access, including after resume.
  /// Previously approved permissions are not used while refresh is pending.
  Future<void> refresh() async {
    if (_disposed || _locallyBlocked || _fingerprint == null) return;
    _resumeChecking = false;
    _nativeIdentityPending = false;
    _resumeFailure = null;
    final fingerprint = _fingerprint;
    final generation = ++_generation;
    final previouslySelected = _selectedId;
    _activeSupplier = null;
    _account = null;
    _stage = SupplierAccessStage.checking;
    _notice = null;
    _publish();
    try {
      final result = await _loadAccountAfterClerkSync(generation, fingerprint);
      final account = SupplierV21Identity.fromJson(result.requireObject());
      if (!_current(generation, fingerprint)) return;
      _account = account;
      if (account.suppliers.isEmpty) {
        _selectedId = null;
        _stage = SupplierAccessStage.noSupplier;
        _publish();
        return;
      }
      final matching = account.suppliers.where(
        (member) => member.supplierId == previouslySelected,
      );
      final desired = matching.isEmpty ? null : matching.first;
      final single =
          account.suppliers.length == 1 ? account.suppliers.first : null;
      final target = desired ?? single;
      if (target == null) {
        _selectedId = null;
        _stage = SupplierAccessStage.chooseSupplier;
        _publish();
        return;
      }
      await _verifySupplier(target, generation, fingerprint);
    } on SupplierV21Exception catch (error) {
      if (_current(generation, fingerprint)) _fail(error);
    } on FormatException {
      if (_current(generation, fingerprint)) {
        _stage = SupplierAccessStage.accessDenied;
        _notice = SupplierAuthNotice.backendReturnedInvalidSupplierAccessRecord;
        _publish();
      }
    } catch (_) {
      if (_current(generation, fingerprint)) {
        _stage = SupplierAccessStage.unavailable;
        _notice = SupplierAuthNotice.couldNotVerifyYourSupplierAccountPlease;
        _publish();
      }
    }
  }

  /// Routine foreground checks retain the mounted navigator and draft fields.
  /// The gate hides and blocks the existing subtree until the server confirms
  /// access. A changed identity, supplier, or role still destroys old routes.
  Future<void> revalidateOnResume() async {
    if (_disposed ||
        _locallyBlocked ||
        _fingerprint == null ||
        _busy ||
        _resumeChecking) {
      return;
    }
    if (!_hasMountedAccount) return;
    if (_nativeIdentityPending || _nativeUncertain(_clerk.identity.value)) {
      _holdForNativeIdentity();
      if (_nativeProbe) return;
      _nativeProbe = true;
      try {
        await _clerk.initialize();
        if (!_disposed && !_locallyBlocked) _onNativeIdentity();
      } catch (_) {
        // The draft remains blocked and can be retried.
      } finally {
        _nativeProbe = false;
      }
      return;
    }

    final fingerprint = _fingerprint;
    final generation = ++_generation;
    final prior = _activeSupplier;
    final accountId = _account?.id;
    _resumeChecking = true;
    _resumeFailure = null;
    _publish();
    try {
      final result = await _api.get('/api/v2/me');
      final account = SupplierV21Identity.fromJson(result.requireObject());
      if (!_current(generation, fingerprint)) return;
      if (account.id != accountId) {
        throw const FormatException('Account changed during verification');
      }
      final matching = account.suppliers.where(
        (member) => member.supplierId == prior?.supplierId,
      );
      final candidate = matching.isNotEmpty
          ? matching.single
          : prior == null && account.suppliers.length == 1
              ? account.suppliers.single
              : null;
      SupplierV21Membership? verified;
      if (candidate != null) {
        final access = await _api.get(
          '/api/v2/suppliers/${candidate.supplierId}/access',
        );
        verified = SupplierV21Membership.fromJson(access.requireObject());
        if (!_current(generation, fingerprint)) return;
        if (verified.supplierId != candidate.supplierId ||
            verified.role != candidate.role) {
          throw const FormatException('Supplier membership changed');
        }
      }
      _account = account;
      _activeSupplier = verified;
      _selectedId = verified?.supplierId;
      _stage = verified != null
          ? SupplierAccessStage.authorized
          : account.suppliers.isEmpty
              ? SupplierAccessStage.noSupplier
              : SupplierAccessStage.chooseSupplier;
      _notice = null;
    } on SupplierV21Exception catch (error) {
      if (!_current(generation, fingerprint)) return;
      if (error.problem == SupplierV21Problem.network ||
          error.problem == SupplierV21Problem.server ||
          error.problem == SupplierV21Problem.rateLimited) {
        _resumeFailure =
            SupplierAuthNotice.couldNotVerifyAccessYourUnsavedChanges;
      } else {
        _account = null;
        _selectedId = null;
        _fail(error);
      }
    } on FormatException {
      if (!_current(generation, fingerprint)) return;
      _clear(SupplierAccessStage.accessDenied);
    } catch (_) {
      if (!_current(generation, fingerprint)) return;
      _resumeFailure =
          SupplierAuthNotice.couldNotVerifyAccessYourUnsavedChanges;
    } finally {
      if (_current(generation, fingerprint)) {
        _resumeChecking = false;
        _publish();
      }
    }
  }

  /// Explicit switch: clear old access before checking selected membership.
  Future<void> selectSupplier(String supplierId) async {
    if (_disposed ||
        _locallyBlocked ||
        _fingerprint == null ||
        _account == null) {
      return;
    }
    final choices = _account!.suppliers.where(
      (item) => item.supplierId == supplierId,
    );
    if (choices.length != 1) {
      _selectedId = null;
      _activeSupplier = null;
      _stage = SupplierAccessStage.accessDenied;
      _notice = SupplierAuthNotice.thisSupplierDoesNotBelongToYour;
      _publish();
      return;
    }
    final fingerprint = _fingerprint;
    final generation = ++_generation;
    _resumeChecking = false;
    _nativeIdentityPending = false;
    _resumeFailure = null;
    _activeSupplier = null;
    _selectedId = null;
    _stage = SupplierAccessStage.checking;
    _notice = null;
    _publish();
    try {
      await _verifySupplier(choices.single, generation, fingerprint);
    } on SupplierV21Exception catch (error) {
      if (_current(generation, fingerprint)) _fail(error);
    } on FormatException {
      if (_current(generation, fingerprint)) {
        _stage = SupplierAccessStage.accessDenied;
        _notice =
            SupplierAuthNotice.supplierPermissionsChangedRefreshYourAccount;
        _publish();
      }
    } catch (_) {
      if (_current(generation, fingerprint)) {
        _stage = SupplierAccessStage.unavailable;
        _notice = SupplierAuthNotice.couldNotVerifyThisSupplierPleaseRetry;
        _publish();
      }
    }
  }

  Future<void> _verifySupplier(
    SupplierV21Membership candidate,
    int generation,
    String? fingerprint,
  ) async {
    final route = '/api/v2/suppliers/${candidate.supplierId}/access';
    final result = await _api.get(route);
    final verified = SupplierV21Membership.fromJson(result.requireObject());
    if (!_current(generation, fingerprint)) return;
    if (verified.supplierId != candidate.supplierId ||
        verified.role != candidate.role) {
      throw const FormatException(
        'Supplier membership changed during verification',
      );
    }
    _selectedId = verified.supplierId;
    _activeSupplier = verified;
    _stage = SupplierAccessStage.authorized;
    _notice = null;
    _publish();
  }

  void showSupplierChooser() {
    if (_disposed ||
        _stage != SupplierAccessStage.authorized ||
        _account == null ||
        _account!.suppliers.length < 2) {
      return;
    }
    _generation++;
    _resumeChecking = false;
    _nativeIdentityPending = false;
    _resumeFailure = null;
    _activeSupplier = null;
    _selectedId = null;
    _stage = SupplierAccessStage.chooseSupplier;
    _publish();
  }

  void _fail(SupplierV21Exception error) {
    _activeSupplier = null;
    _stage = switch (error.problem) {
      SupplierV21Problem.authentication => SupplierAccessStage.sessionExpired,
      SupplierV21Problem.forbidden ||
      SupplierV21Problem.notFound =>
        SupplierAccessStage.accessDenied,
      SupplierV21Problem.configuration => SupplierAccessStage.misconfigured,
      _ => SupplierAccessStage.unavailable,
    };
    _notice = switch (_stage) {
      SupplierAccessStage.sessionExpired =>
        SupplierAuthNotice.yourSessionExpiredSignInAgain,
      SupplierAccessStage.accessDenied =>
        SupplierAuthNotice.thisAccountDoesNotCurrentlyHaveAccess,
      SupplierAccessStage.misconfigured =>
        SupplierAuthNotice.splyzoIsNotConfiguredForThisBuild,
      _ => SupplierAuthNotice.secureAccountVerificationIsUnavailablePleaseRetry,
    };
    _publish();
  }

  Future<void> authenticate({String mode = 'signInOrUp'}) async {
    if (_busy || _disposed) return;
    _busy = true;
    _locallyBlocked = false;
    _notice = null;
    _publish();
    try {
      final signedIn = await _clerk.authenticate(mode: mode);
      if (_disposed) return;
      if (!signedIn) {
        _notice = SupplierAuthNotice.signInWasCancelled;
      } else {
        final prior = _fingerprint;
        _onNativeIdentity();
        if (prior != null &&
            prior == _fingerprint &&
            _stage != SupplierAccessStage.checking &&
            _stage != SupplierAccessStage.authorized) {
          // Native SDK may reuse the same session after reauthentication.
          // Recheck the backend even if no identity-change event was emitted.
          await refresh();
        }
      }
    } catch (_) {
      if (!_disposed) {
        _notice = SupplierAuthNotice.clerkSignInCouldNotOpenCheck;
      }
    } finally {
      _busy = false;
      _publish();
    }
  }

  /// Local business access disappears immediately; never claim remote Clerk
  /// session revocation when the SDK did not confirm it.
  Future<void> signOut() async {
    if (_busy || _disposed) return;
    _locallyBlocked = true;
    _fingerprint = null;
    _notice = null;
    _clear(SupplierAccessStage.signedOut);
    _busy = true;
    _publish();
    try {
      final revoked = await _clerk.signOut();
      if (!_disposed && !revoked) {
        _notice = SupplierAuthNotice.signedOutLocallyRemoteRevocationWasNot;
      }
    } catch (_) {
      if (!_disposed) {
        _notice = SupplierAuthNotice.accessIsHiddenHereNativeSignOut;
      }
    } finally {
      _busy = false;
      _publish();
    }
  }

  @override
  void dispose() {
    _disposed = true;
    _generation++;
    _clerk.identity.removeListener(_onNativeIdentity);
    _api.close();
    super.dispose();
  }
}
