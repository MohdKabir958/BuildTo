import 'dart:async';
import 'dart:convert';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter/foundation.dart';
import 'package:kraveo_ui/kraveo_ui.dart'
    show ClerkIdentity, ClerkSessions, GrozoAuthConfig;
import 'customer_api.dart';

const _remoteSignOutIncomplete =
    'Signed out on this device, but remote revocation could not complete. Please retry when online.';

abstract class CustomerIdentity {
  ValueListenable<ClerkIdentity> get identity;
  Future<void> initialize();
  Future<bool> authenticate({String mode = 'signInOrUp'});
  Future<String?> token({bool forceRefresh = false});
  Future<bool> signOut();
}

class NativeCustomerIdentity implements CustomerIdentity {
  final sessions = ClerkSessions.instance;
  @override
  ValueListenable<ClerkIdentity> get identity => sessions.identity;
  @override
  Future<void> initialize() => sessions.initialize();
  @override
  Future<bool> authenticate({String mode = 'signInOrUp'}) =>
      sessions.authenticate(mode: mode);
  @override
  Future<String?> token({bool forceRefresh = false}) =>
      sessions.token(forceRefresh: forceRefresh);
  @override
  Future<bool> signOut() => sessions.signOut();
}

/// Identity of a delivery location: any change (even same address id with
/// edited line2/PIN/GPS/consent) makes address-scoped prices, offers and
/// cart availability stale, so surfaces must reset.
String addressLocationFingerprint(Data? a) {
  if (a == null) return '';
  String v(String key) => '${a[key] ?? ''}'.trim();
  final city = v('cityId').isNotEmpty
      ? v('cityId')
      : (v('cityName').isNotEmpty ? v('cityName') : v('city'));
  return [
    v('id'),
    city,
    v('line1'),
    v('line2'),
    v('locality'),
    v('postalCode'),
    v('latitude'),
    v('longitude'),
    '${a['gpsConsent'] == true}',
  ].join('|');
}

class CustomerSession extends ChangeNotifier {
  CustomerSession(
      {required this.api, required this.auth, FlutterSecureStorage? storage})
      : _storage = storage ??
            (auth is NativeCustomerIdentity
                ? const FlutterSecureStorage()
                : null) {
    api.onUnauthorized = () {
      _reauthenticate = true;
      _lostAccess();
    };
    auth.identity.addListener(_identityChanged);
  }
  final CustomerApi api;
  final CustomerIdentity auth;
  final FlutterSecureStorage? _storage;
  int? _restoredShoppingEpoch;
  Data? pendingCheckout;
  String? shoppingNotice;
  Future<void> _storageWrites = Future<void>.value();
  String? get _shoppingKey {
    final id = user?['id']?.toString();
    if (id == null || id.isEmpty) return null;
    return 'splyzo.shopping.v1.${base64Url.encode(utf8.encode('${api.origin.origin}|$id'))}';
  }

  Future<void> persistShopping() async {
    final store = _storage;
    final key = _shoppingKey;
    if (store == null || key == null) return;
    final value = jsonEncode({
      'addressId': address?['id'],
      'deals': selectedDeals,
      'pendingCheckout': pendingCheckout
    });
    final write = _storageWrites
        .catchError((Object _) {})
        .then((_) => store.write(key: key, value: value));
    _storageWrites = write;
    await write;
  }

  Future<void> savePendingCheckout(Data attempt) async {
    final ids = attempt['confirmationIds'];
    final count = attempt['confirmationCount'];
    if (field(attempt, 'quoteId').trim().isEmpty ||
        field(attempt, 'key').trim().isEmpty ||
        ids is! List ||
        ids.any((id) => id is! String || id.trim().isEmpty) ||
        (count != null && (count is! int || count != ids.length))) {
      throw const CustomerProblem(
          'Order recovery details could not be verified. Check the latest price.');
    }
    if (pendingCheckout != null &&
        pendingCheckout?['quoteId'] != attempt['quoteId']) {
      throw const CustomerProblem(
          'Check your previous order before placing another.');
    }
    pendingCheckout = attempt;
    try {
      await persistShopping();
    } catch (_) {
      throw const CustomerProblem(
          'Could not save order recovery details. Check your device storage and try again.');
    }
    _notify();
  }

  Future<void> clearPendingCheckout({bool placed = false}) async {
    if (placed) selectedDeals.clear();
    pendingCheckout = null;
    await persistShopping();
    _notify();
  }

  Future<void> _restoreShopping(int requestedEpoch) async {
    if (_restoredShoppingEpoch == requestedEpoch) return;
    _restoredShoppingEpoch = requestedEpoch;
    final key = _shoppingKey;
    final store = _storage;
    if (key == null || store == null) return;
    try {
      await _storageWrites.catchError((Object _) {});
      final raw = await store.read(key: key);
      if (requestedEpoch != epoch || raw == null) return;
      final saved = object(jsonDecode(raw));
      final attempt = object(saved['pendingCheckout']);
      if (field(attempt, 'quoteId').isNotEmpty &&
          field(attempt, 'key').isNotEmpty) {
        pendingCheckout = attempt;
      }
      final addressId = saved['addressId'];
      if (addressId != null) {
        final addresses = await api.addresses();
        if (requestedEpoch != epoch) return;
        final matches = addresses.where((a) => a['id'] == addressId);
        if (matches.isNotEmpty) {
          if (addressLocationFingerprint(address) !=
              addressLocationFingerprint(matches.first)) {
            addressEpoch++;
            selectedDeals.clear();
            homeAreaId = null;
          }
          address = matches.first;
          for (final entry in object(saved['deals']).entries) {
            final deal = object(entry.value);
            if (deal['addressId'] == addressId &&
                deal['listingId'] == entry.key) {
              selectedDeals[entry.key] = deal;
            }
          }
        } else {
          shoppingNotice =
              'Your saved delivery address is unavailable. Choose another address and check any deals again.';
        }
      }
    } catch (_) {
      if (requestedEpoch == epoch) {
        shoppingNotice =
            'Could not restore saved checkout selections. Review your orders and discounts before paying.';
      }
    }
  }

  Data? user;
  Data? address;
  String? homeAreaId;

  /// Bumped whenever the delivery address identity or its location fields
  /// change. Address-scoped surfaces key/reset on this (not [epoch], which
  /// is identity-only and resets the navigator) so stale home/product/
  /// similar/cart data from the old address is dropped, never shown.
  int addressEpoch = 0;
  String get addressScope => '$epoch:$addressEpoch:${address?['id']}';
  final selectedDeals = <String, Data>{};
  int epoch = 0;
  ({
    String productId,
    String offerId,
    String quantity,
    String name,
    int epoch
  })? _resumeOffer;
  bool busy = false;
  String? authNotice;
  String? _identityKey;
  bool _disposed = false;
  bool _reauthenticate = false;
  Future<void>? _restoring;
  int? _restoreEpoch;
  bool get signedIn => user != null;
  void _notify() {
    if (!_disposed) notifyListeners();
  }

  void _lostAccess() {
    api.invalidate();
    epoch++;
    addressEpoch++;
    user = null;
    address = null;
    homeAreaId = null;
    pendingCheckout = null;
    shoppingNotice = null;
    _restoredShoppingEpoch = null;
    selectedDeals.clear();
    _resumeOffer = null;
    _notify();
  }

  void _identityChanged() {
    final i = auth.identity.value;
    final key = '${i.userId}:${i.sessionId}:${i.signedIn}';
    if (key == _identityKey) return;
    _identityKey = key;
    _reauthenticate = false;
    _lostAccess();
    if (i.signedIn && !busy) unawaited(restore());
  }

  Future<void> start() async {
    try {
      if (!GrozoAuthConfig.usesClerk && auth is NativeCustomerIdentity) {
        authNotice = 'Secure sign-in is not configured for this build.';
        return;
      }
      await auth.initialize();
      if (auth.identity.value.signedIn) await restore();
    } catch (_) {
      authNotice = 'Sign-in could not connect. You can still browse materials.';
    } finally {
      _notify();
    }
  }

  Future<void> restore() {
    final current = _restoring;
    if (_restoreEpoch == epoch && current != null) return current;
    final requestedEpoch = epoch;
    _restoreEpoch = requestedEpoch;
    final request = _restore(requestedEpoch).whenComplete(() {
      if (_restoreEpoch == requestedEpoch) _restoring = null;
    });
    return _restoring = request;
  }

  Future<void> _restore(int requestedEpoch) async {
    try {
      final me = await api.me();
      if (requestedEpoch != epoch) return;
      user = me;
      await _restoreShopping(requestedEpoch);
      if (requestedEpoch != epoch) return;
      authNotice = null;
      _reauthenticate = false;
    } catch (error) {
      if (requestedEpoch != epoch) return;
      if (error is CustomerProblem && [401, 403].contains(error.status)) {
        _reauthenticate = error.status == 401;
        _lostAccess();
      }
      authNotice = error is CustomerProblem
          ? error.message
          : 'Sign-in could not connect. Please retry.';
    }
    _notify();
  }

  Future<void> signIn({String mode = 'signInOrUp'}) async {
    if (busy) return;
    busy = true;
    _notify();
    try {
      if (!GrozoAuthConfig.usesClerk && auth is NativeCustomerIdentity) {
        throw const CustomerProblem(
          'Secure sign-in is not configured for this build.',
        );
      }
      await auth.initialize();
      if (_reauthenticate && auth.identity.value.signedIn) {
        bool revoked;
        try {
          revoked = await auth.signOut();
        } catch (_) {
          revoked = false;
        }
        if (!revoked) {
          _lostAccess();
          throw const CustomerProblem(
            'Sign-out could not complete. Please retry.',
          );
        }
      }
      if (!auth.identity.value.signedIn &&
          !await auth.authenticate(mode: mode)) {
        return;
      }
      await restore();
      if (user == null) {
        throw CustomerProblem(
          authNotice ?? 'Your account is not ready. Please retry.',
        );
      }
    } finally {
      busy = false;
      _notify();
    }
  }

  // Only public catalog identifiers and the user's requested quantity survive
  // a successful sign-in. Never carry a cart, address, token or private route.
  Future<void> signInForOffer({
    required String productId,
    required String offerId,
    required String quantity,
    required String name,
  }) async {
    if (signedIn || busy || productId.isEmpty || offerId.isEmpty) return;
    await signIn();
    if (!signedIn || _disposed) return;
    _resumeOffer = (
      productId: productId,
      offerId: offerId,
      quantity: quantity,
      name: name,
      epoch: epoch,
    );
    _notify();
  }

  ({String productId, String offerId, String quantity, String name, int epoch})?
      takeResumeOffer() {
    final intent = _resumeOffer;
    _resumeOffer = null;
    return signedIn && intent?.epoch == epoch ? intent : null;
  }

  Future<void> signOut() async {
    // Local private state is cleared first and again after the remote
    // call: a throwing/false remote sign-out must never leave the
    // previous account's address, deals or checkout on this device.
    _lostAccess();
    bool remoteRevoked;
    try {
      remoteRevoked = await auth.signOut();
    } catch (_) {
      _lostAccess();
      throw const CustomerProblem(_remoteSignOutIncomplete);
    }
    _lostAccess();
    if (!remoteRevoked) {
      throw const CustomerProblem(_remoteSignOutIncomplete);
    }
  }

  void chooseAddress(Data? value) {
    if (addressLocationFingerprint(address) !=
        addressLocationFingerprint(value)) {
      addressEpoch++;
      selectedDeals.clear();
      homeAreaId = null;
    }
    address = value;
    unawaited(persistShopping().catchError((Object _) {
      shoppingNotice =
          'Saved shopping selections could not be stored. Review discounts before paying.';
      _notify();
    }));
    _notify();
  }

  void chooseHomeArea(String? value) {
    if (homeAreaId == value) return;
    homeAreaId = value;
    _notify();
  }

  @override
  void dispose() {
    _disposed = true;
    auth.identity.removeListener(_identityChanged);
    api.onUnauthorized = null;
    api.close();
    super.dispose();
  }
}
