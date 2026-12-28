import 'dart:async';

import 'package:flutter/material.dart';
import 'package:splyzo_ui/splyzo_ui.dart';

import '../api/supplier_v21_api.dart';
import '../catalog/supplier_catalog_models.dart';
import '../design/buildto_components.dart';

/// Batch 5 supplier inbox. In-app only (no push claim): the shell polls
/// unreadCount while the app is open and shows a badge. Payloads carry IDs
/// only; titles are re-worded in the chosen language from the event type.
class SupplierNotification {
  const SupplierNotification({
    required this.id,
    required this.title,
    required this.body,
    required this.deepLink,
    required this.payload,
    required this.createdAt,
    this.readAt,
  });

  final String id, title, body, deepLink;
  final Map<String, dynamic> payload;
  final DateTime createdAt;
  final DateTime? readAt;

  bool get unread => readAt == null;
  String get eventType => '${payload['eventType'] ?? ''}';

  SupplierNotification copyWith({DateTime? readAt}) => SupplierNotification(
        id: id,
        title: title,
        body: body,
        deepLink: deepLink,
        payload: payload,
        createdAt: createdAt,
        readAt: readAt ?? this.readAt,
      );

  factory SupplierNotification.parse(Object? value) {
    final json = catalogObject(value);
    final created = DateTime.tryParse('${json['createdAt']}');
    if (created == null) {
      throw const FormatException('Invalid notification date');
    }
    final payload = json['payload'];
    return SupplierNotification(
      id: catalogId(json['id']),
      title: catalogString(json['title'], max: 300),
      body: json['body'] is String ? json['body'] as String : '',
      deepLink: json['deepLink'] is String ? json['deepLink'] as String : '',
      payload:
          payload is Map<String, dynamic> ? payload : const <String, dynamic>{},
      createdAt: created,
      readAt: json['readAt'] == null
          ? null
          : DateTime.tryParse('${json['readAt']}'),
    );
  }
}

class SupplierNotificationPage {
  const SupplierNotificationPage({
    required this.items,
    required this.unreadCount,
    this.nextCursor,
  });
  final List<SupplierNotification> items;
  final int unreadCount;
  final String? nextCursor;
}

class SupplierNotificationsRepository {
  const SupplierNotificationsRepository(this.client);
  final SupplierV21Api client;

  Future<SupplierNotificationPage> inbox({String? cursor}) async {
    final data = (await client.get('/api/v2/me/notifications',
            query: {if (cursor != null) 'cursor': cursor, 'limit': '50'}))
        .data;
    final page = catalogObject(data);
    final rawItems = page['items'];
    if (rawItems is! List) {
      throw const FormatException('Invalid notification page');
    }
    final unread = page['unreadCount'];
    return SupplierNotificationPage(
      items: rawItems.map(SupplierNotification.parse).toList(),
      unreadCount: unread is int && unread >= 0 ? unread : 0,
      nextCursor:
          page['nextCursor'] is String ? page['nextCursor'] as String : null,
    );
  }

  Future<int> unreadCount() async => (await inbox()).unreadCount;

  Future<void> markRead(String id) async {
    await client.request(
        'POST', '/api/v2/me/notifications/${catalogId(id)}/read',
        body: {});
  }

  /// Public support contact (admin-configured; nulls when not configured).
  Future<({String? phone, String? whatsapp})> supportContact() async {
    final data =
        (await client.get('/api/v2/support/contact', requiresAuth: false)).data;
    final row = catalogObject(data);
    return (
      phone:
          row['supportPhone'] is String ? row['supportPhone'] as String : null,
      whatsapp: row['supportWhatsapp'] is String
          ? row['supportWhatsapp'] as String
          : null,
    );
  }
}

/// Where a supplier deepLink goes. Unknown links open nothing (no dead tap).
enum SupplierDeepLinkTarget { orders, checkoutRequests, none }

SupplierDeepLinkTarget supplierDeepLinkTarget(String deepLink) {
  if (deepLink.startsWith('/supplier/orders/')) {
    return SupplierDeepLinkTarget.orders;
  }
  if (deepLink.startsWith('/supplier/checkout-requests/')) {
    return SupplierDeepLinkTarget.checkoutRequests;
  }
  return SupplierDeepLinkTarget.none;
}

/// Simple localised title/body for known events; server text otherwise.
({String title, String body}) supplierNotificationText(
    SupplierNotification notice, SplyzoStrings strings) {
  return switch (notice.eventType) {
    'SUPPLIER_ORDER_READY_TO_ACCEPT' => (
        title: strings.newOrderAlert,
        body: strings.ordersHelp
      ),
    'CHECKOUT_DELIVERY_REQUESTED' => (
        title: strings.deliveryTime,
        body: strings.waitingSupplier
      ),
    'CHECKOUT_DELIVERY_CONFIRMED' => (
        title: strings.deliveryTime,
        body: strings.viewRequest
      ),
    'CHECKOUT_DELIVERY_REVOKED' => (
        title: strings.deliveryTime,
        body: strings.timeOver
      ),
    'SUPPLIER_ORDER_CANCELLED' => (
        title: strings.orders,
        body: strings.viewOrder
      ),
    _ => (title: notice.title, body: notice.body),
  };
}

class SupplierNotificationsView extends StatefulWidget {
  const SupplierNotificationsView({
    super.key,
    required this.repository,
    required this.onOpenTarget,
    this.onUnreadChanged,
  });

  final SupplierNotificationsRepository repository;
  final void Function(SupplierDeepLinkTarget target) onOpenTarget;
  final void Function(int unread)? onUnreadChanged;

  @override
  State<SupplierNotificationsView> createState() =>
      _SupplierNotificationsViewState();
}

class _SupplierNotificationsViewState extends State<SupplierNotificationsView> {
  List<SupplierNotification> items = const [];
  String? cursor;
  bool loading = true;
  String? error;
  int generation = 0;

  @override
  void initState() {
    super.initState();
    unawaited(refresh());
  }

  @override
  void dispose() {
    generation++;
    super.dispose();
  }

  Future<void> refresh({bool more = false}) async {
    final ticket = ++generation;
    setState(() {
      loading = true;
      error = null;
      if (!more) {
        items = const [];
        cursor = null;
      }
    });
    try {
      final page = await widget.repository.inbox(cursor: more ? cursor : null);
      if (!mounted || ticket != generation) return;
      setState(() {
        items = more ? [...items, ...page.items] : page.items;
        cursor = page.nextCursor;
        loading = false;
      });
      widget.onUnreadChanged?.call(page.unreadCount);
    } catch (_) {
      if (!mounted || ticket != generation) return;
      setState(() {
        loading = false;
        error = 'load';
      });
    }
  }

  Future<void> _tap(SupplierNotification notice) async {
    if (notice.unread) {
      try {
        await widget.repository.markRead(notice.id);
        if (!mounted) return;
        setState(() {
          items = items
              .map((n) =>
                  n.id == notice.id ? n.copyWith(readAt: DateTime.now()) : n)
              .toList();
        });
        widget.onUnreadChanged?.call(items.where((n) => n.unread).length);
      } catch (_) {
        // Opening the order matters more than the read flag; retry on refresh.
      }
    }
    final target = supplierDeepLinkTarget(notice.deepLink);
    if (target != SupplierDeepLinkTarget.none && mounted) {
      Navigator.of(context).maybePop();
      widget.onOpenTarget(target);
    }
  }

  @override
  Widget build(BuildContext context) {
    final strings = context.splyzo;
    return Scaffold(
      appBar: AppBar(title: Text(strings.notifications)),
      body: SafeArea(
        child: RefreshIndicator(
          onRefresh: () => refresh(),
          child: ListView(
            key: const Key('supplier-notifications'),
            physics: const AlwaysScrollableScrollPhysics(),
            padding: const EdgeInsets.fromLTRB(16, 14, 16, 28),
            children: [
              if (loading && items.isEmpty)
                const Padding(
                  padding: EdgeInsets.all(28),
                  child: Center(child: CircularProgressIndicator()),
                )
              else if (error != null && items.isEmpty)
                BuildToStatePanel(
                  title: strings.noUpdatesYet,
                  message: strings.updatesHere,
                  actionLabel: strings.refresh,
                  onAction: () => unawaited(refresh()),
                )
              else if (items.isEmpty)
                BuildToStatePanel(
                  title: strings.noUpdatesYet,
                  message: strings.updatesHere,
                  icon: Icons.notifications_none_rounded,
                ),
              for (final notice in items)
                Padding(
                  padding: const EdgeInsets.only(bottom: 10),
                  child: BuildToCard(
                    child: ListTile(
                      contentPadding: EdgeInsets.zero,
                      leading: Icon(
                        notice.unread
                            ? Icons.notifications_active_rounded
                            : Icons.notifications_none_rounded,
                        color: notice.unread
                            ? SplyzoColors.orangeDark
                            : SplyzoColors.textGrey,
                      ),
                      title: Text(
                        supplierNotificationText(notice, strings).title,
                        style: TextStyle(
                          fontWeight:
                              notice.unread ? FontWeight.w800 : FontWeight.w600,
                        ),
                      ),
                      subtitle:
                          Text(supplierNotificationText(notice, strings).body),
                      trailing: supplierDeepLinkTarget(notice.deepLink) ==
                              SupplierDeepLinkTarget.none
                          ? null
                          : const Icon(Icons.chevron_right_rounded),
                      onTap: () => unawaited(_tap(notice)),
                    ),
                  ),
                ),
              if (cursor != null && !loading)
                OutlinedButton(
                  onPressed: () => unawaited(refresh(more: true)),
                  child: Text(strings.refresh),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Bell with unread badge; polls while mounted (app open). Poll failures are
/// silent — the badge simply keeps its last known count.
class SupplierNotificationBell extends StatefulWidget {
  const SupplierNotificationBell({
    super.key,
    required this.repository,
    required this.onPressed,
    this.pollInterval = const Duration(seconds: 45),
  });

  final SupplierNotificationsRepository repository;
  final VoidCallback onPressed;
  final Duration pollInterval;

  @override
  State<SupplierNotificationBell> createState() =>
      SupplierNotificationBellState();
}

class SupplierNotificationBellState extends State<SupplierNotificationBell>
    with WidgetsBindingObserver {
  int unread = 0;
  Timer? _timer;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    unawaited(poll());
    _timer = Timer.periodic(widget.pollInterval, (_) => unawaited(poll()));
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) unawaited(poll());
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _timer?.cancel();
    super.dispose();
  }

  Future<void> poll() async {
    if (_busy) return;
    _busy = true;
    try {
      final count = await widget.repository.unreadCount();
      if (mounted) setState(() => unread = count);
    } catch (_) {
      // Keep last count; next poll retries.
    } finally {
      _busy = false;
    }
  }

  void setUnread(int count) {
    if (mounted) setState(() => unread = count);
  }

  @override
  Widget build(BuildContext context) {
    final strings = context.splyzo;
    final label = unread > 0
        ? '${strings.notifications}: $unread'
        : strings.notifications;
    return Semantics(
      button: true,
      label: label,
      child: IconButton(
        key: const Key('supplier-notification-bell'),
        tooltip: label,
        onPressed: widget.onPressed,
        icon: Badge(
          isLabelVisible: unread > 0,
          label: Text(unread > 99 ? '99+' : '$unread'),
          child: const Icon(Icons.notifications_none_rounded),
        ),
      ),
    );
  }
}
