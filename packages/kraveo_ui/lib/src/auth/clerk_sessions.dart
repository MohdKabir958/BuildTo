import 'dart:async';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

abstract final class GrozoAuthConfig {
  static const mode = String.fromEnvironment(
    'AUTH_MODE',
    defaultValue: 'legacy',
  );
  static const preview = bool.fromEnvironment(
    'AUTH_PREVIEW',
    defaultValue: false,
  );
  static bool get usesClerk {
    if (!const ['legacy', 'clerk-test', 'clerk'].contains(mode))
      throw StateError('Invalid authentication mode.');
    return mode != 'legacy';
  }
}

class ClerkIdentity {
  const ClerkIdentity({
    required this.ready,
    required this.signedIn,
    this.userId,
    this.sessionId,
    this.name,
    this.email,
  });
  final bool ready, signedIn;
  final String? userId, sessionId, name, email;
  factory ClerkIdentity.fromMap(Map<dynamic, dynamic> map) {
    String? text(Object? value) =>
        value is String && value.isNotEmpty ? value : null;
    final userId = text(map['userId']);
    final sessionId = text(map['sessionId']);
    // Identity fields exist only for a complete signed-in session; a
    // signed-out or half-formed snapshot carries no identity at all.
    final signedIn = map['signedIn'] == true && sessionId != null;
    return ClerkIdentity(
      ready: map['ready'] == true,
      signedIn: signedIn,
      userId: signedIn ? userId : null,
      sessionId: signedIn ? sessionId : null,
      name: signedIn ? text(map['name']) : null,
      email: signedIn ? text(map['email']) : null,
    );
  }
}

/// Native SDK is the only owner of credentials, persistence, refresh and authentication UI.
class ClerkSessions {
  ClerkSessions({MethodChannel? channel, Stream<dynamic>? events})
      : _channel = channel ?? const MethodChannel('in.grozo/clerk'),
        _events = events;
  static final instance = ClerkSessions();
  final MethodChannel _channel;
  final Stream<dynamic>? _events;
  final identity = ValueNotifier(
    const ClerkIdentity(ready: false, signedIn: false),
  );
  StreamSubscription<dynamic>? _subscription;
  Future<void>? _initializing;
  int _epoch = 0;

  /// Bumped by sign-out, session switch and each new authenticate call.
  /// A native auth/switch result captured under an older auth epoch is
  /// stale and must never resurrect a signed-out or switched identity.
  int _authEpoch = 0;
  int _identityRevision = 0;
  bool _locallySignedOut = false;
  void Function(ClerkIdentity identity)? onIdentityChanged;
  Future<void> Function()? beforeAccountChange;

  void _accept(dynamic raw) {
    if (raw is! Map) return;
    final next = ClerkIdentity.fromMap(raw);
    // Late native events cannot resurrect a locally signed-out identity.
    if (_locallySignedOut && next.signedIn) return;
    final previous = identity.value;
    _identityRevision++;
    identity.value = next;
    if (next.userId != previous.userId ||
        next.sessionId != previous.sessionId) {
      _epoch++;
      onIdentityChanged?.call(next);
    }
  }

  Future<void> initialize() =>
      _initializing ??= _initialize().catchError((Object error) {
        _initializing = null;
        throw error;
      });
  Future<void> _initialize() async {
    _subscription ??= (_events ??
            const EventChannel(
              'in.grozo/clerk/events',
            ).receiveBroadcastStream())
        .listen(_accept, onError: (Object _) {});
    _accept(await _channel.invokeMapMethod<String, dynamic>('initialize'));
  }

  /// Ask the SDK for a fresh identity when its event stream is inconclusive.
  /// A late probe must never overwrite a newer native event or local logout.
  Future<void> refreshIdentity() async {
    await initialize();
    if (_locallySignedOut) return;
    final revision = _identityRevision;
    final epoch = _epoch;
    final snapshot = await _channel.invokeMapMethod<String, dynamic>('session');
    if (!_locallySignedOut &&
        revision == _identityRevision &&
        epoch == _epoch) {
      _accept(snapshot);
    }
  }

  Future<bool> authenticate({String mode = 'signInOrUp'}) async {
    if (!const ['signInOrUp', 'signIn', 'signUp'].contains(mode))
      throw ArgumentError('Unsupported sign-in flow.');
    final epoch = ++_authEpoch;
    await initialize();
    // Sign-out/switch during initialization cancels this attempt.
    if (epoch != _authEpoch) return false;
    try {
      final state = await _channel.invokeMapMethod<String, dynamic>(
        'authenticate',
        {'mode': mode},
      );
      // Late success after sign-out/switch cannot resurrect identity.
      if (epoch != _authEpoch) return false;
      final next = state == null ? null : ClerkIdentity.fromMap(state);
      if (next == null || !next.signedIn) return false;
      // A fresh sign-in after a local-only sign-out (remote revocation
      // unconfirmed) proceeds: local clear already happened, and this
      // explicit authentication is the new identity.
      _locallySignedOut = false;
      _accept(state);
      return identity.value.signedIn;
    } on PlatformException catch (error) {
      if (error.code == 'AUTH_CANCELLED') return false;
      rethrow;
    }
  }

  Future<String?> token({bool forceRefresh = false}) async {
    if (_locallySignedOut) return null;
    await initialize();
    if (_locallySignedOut) return null;
    final epoch = _epoch;
    final token = await _channel.invokeMethod<String>('getToken', {
      'forceRefresh': forceRefresh,
    });
    // A response initiated under the previous account can never authenticate the next account.
    if (_locallySignedOut || epoch != _epoch) return null;
    return token;
  }

  Future<bool> signOut() async {
    _epoch++;
    _authEpoch++;
    _locallySignedOut = true;
    // Local identity clears immediately and stays cleared even if the
    // native call throws; the throw still propagates so callers never
    // mistake it for confirmed remote revocation.
    identity.value = const ClerkIdentity(ready: false, signedIn: false);
    onIdentityChanged?.call(identity.value);
    try {
      final result = await _channel.invokeMapMethod<String, dynamic>('signOut');
      return result?['remoteRevoked'] == true;
    } finally {
      _initializing = null;
      identity.value = const ClerkIdentity(ready: false, signedIn: false);
    }
  }

  Future<void> switchSession(String id) async {
    final startEpoch = _authEpoch;
    await beforeAccountChange?.call();
    if (startEpoch != _authEpoch) {
      throw StateError('Session switch cancelled by sign-out.');
    }
    _epoch++;
    final epoch = ++_authEpoch;
    final state = await _channel.invokeMapMethod<String, dynamic>(
      'setActiveSession',
      {'sessionId': id},
    );
    // Sign-out (or a newer auth action) during the switch wins; the
    // switched identity must not resurrect after it.
    if (epoch != _authEpoch) {
      throw StateError('Session switch cancelled by sign-out.');
    }
    final next = state == null ? null : ClerkIdentity.fromMap(state);
    if (next == null || !next.signedIn) {
      throw StateError('Session switch did not return a signed-in session.');
    }
    _locallySignedOut = false;
    _accept(state);
  }

  Future<void> dispose() async {
    await _subscription?.cancel();
    identity.dispose();
  }
}
