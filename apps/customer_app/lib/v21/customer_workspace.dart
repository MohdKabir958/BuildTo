import 'package:flutter/material.dart';

import 'customer_api.dart';
import 'customer_design.dart';
import 'customer_catalog.dart';
import 'customer_reference_auth.dart';
import 'customer_orders.dart';
import 'customer_rfq.dart';
import 'customer_sourcing.dart';
export 'customer_rfq.dart';

// --- BuildZap-style quick-commerce presentation (Splyzo branding) ---
// Presentation only: existing state, callbacks and navigation are reused
// unchanged. Local colour literals are used on purpose so these screens do
// not depend on design constants that are being updated separately.
const _zapYellow = Color(0xFFFFC400);
const _zapYellowSoft = Color(0xFFFFF3C4);
const _zapBg = Color(0xFFFFF6D8);
const _zapGreen = Color(0xFF0B4F3A);
const _zapBorder = Color(0xFFF0DFAC);
const _zapTitle = TextStyle(
  fontSize: 23,
  fontWeight: FontWeight.w800,
  color: ink,
  height: 1.15,
);

/// White compact card (radius 12) used across cart, orders and profile.
class _ZapCard extends StatelessWidget {
  const _ZapCard({
    super.key,
    required this.child,
    this.color = Colors.white,
    this.padding = 14,
  });
  final Widget child;
  final Color color;
  final double padding;
  @override
  Widget build(BuildContext context) => Material(
        color: color,
        clipBehavior: Clip.antiAlias,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(12),
          side: BorderSide(
            color: color == Colors.white ? _zapBorder : Colors.transparent,
          ),
        ),
        child: Padding(padding: EdgeInsets.all(padding), child: child),
      );
}

/// Compact section header with a yellow accent bar.
class _ZapSection extends StatelessWidget {
  const _ZapSection(this.title)
      : action = null,
        onTap = null,
        padding = const EdgeInsets.only(top: 20, bottom: 10);
  final String title;
  final String? action;
  final VoidCallback? onTap;
  final EdgeInsetsGeometry padding;
  @override
  Widget build(BuildContext context) => Padding(
        padding: padding,
        child: Row(
          children: [
            Container(
              width: 4,
              height: 18,
              decoration: BoxDecoration(
                color: _zapYellow,
                borderRadius: BorderRadius.circular(2),
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                title,
                style: const TextStyle(
                  fontSize: 16,
                  fontWeight: FontWeight.w800,
                  color: ink,
                ),
              ),
            ),
            if (action != null)
              TextButton(onPressed: onTap, child: Text(action!)),
          ],
        ),
      );
}

/// Empty state on a white card with a soft-yellow icon disc.
class _ZapEmpty extends StatelessWidget {
  const _ZapEmpty(
    this.title,
    this.message, {
    this.icon = Icons.inventory_2_outlined,
    this.action,
  });
  final String title, message;
  final IconData icon;
  final Widget? action;
  @override
  Widget build(BuildContext context) => _ZapCard(
        padding: 20,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Center(
              child: CircleAvatar(
                radius: 30,
                backgroundColor: _zapYellowSoft,
                child: Icon(icon, size: 27, color: ink),
              ),
            ),
            const SizedBox(height: 14),
            Text(
              title,
              textAlign: TextAlign.center,
              style: const TextStyle(
                fontSize: 17,
                fontWeight: FontWeight.w800,
                color: ink,
              ),
            ),
            const SizedBox(height: 6),
            Text(
              message,
              textAlign: TextAlign.center,
              style: const TextStyle(color: muted, fontSize: 13, height: 1.5),
            ),
            if (action != null) ...[const SizedBox(height: 16), action!],
          ],
        ),
      );
}

/// Big navy primary CTA (tonal = white outlined secondary), reusing the
/// existing ActionButton busy/error behaviour exactly.
class _ZapActionButton extends StatelessWidget {
  const _ZapActionButton(
    this.text,
    this.action, {
    this.icon,
    this.tonal = false,
  });
  final String text;
  final Future<void> Function()? action;
  final IconData? icon;
  final bool tonal;
  @override
  Widget build(BuildContext context) {
    final shape = RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(12),
    );
    const textStyle = TextStyle(
      fontSize: 15,
      fontWeight: FontWeight.w800,
      fontFamily: 'packages/kraveo_ui/Jakarta',
    );
    return Theme(
      data: Theme.of(context).copyWith(
        filledButtonTheme: FilledButtonThemeData(
          style: FilledButton.styleFrom(
            backgroundColor: ink,
            foregroundColor: Colors.white,
            disabledBackgroundColor: const Color(0xFFC9CEDA),
            disabledForegroundColor: Colors.white,
            minimumSize: const Size(0, 54),
            padding: const EdgeInsets.symmetric(horizontal: 20),
            shape: shape,
            textStyle: textStyle,
          ),
        ),
        outlinedButtonTheme: OutlinedButtonThemeData(
          style: OutlinedButton.styleFrom(
            backgroundColor: Colors.white,
            foregroundColor: ink,
            side: const BorderSide(color: ink, width: 1.2),
            minimumSize: const Size(0, 50),
            padding: const EdgeInsets.symmetric(horizontal: 18),
            shape: shape,
            textStyle: textStyle,
          ),
        ),
      ),
      child: ActionButton(text, action, icon: icon, tonal: tonal),
    );
  }
}

/// Rounded status pill with a status dot.
class _ZapStatusPill extends StatelessWidget {
  const _ZapStatusPill(this.status);
  final String status;
  Color get tone => ['CANCELLED', 'REJECTED', 'FAILED'].contains(status)
      ? const Color(0xFFAB382C)
      : [
          'APPROVED',
          'DELIVERED',
          'FULFILLED',
          'ACTIVE',
          'DEFAULT',
          'CAPTURED',
          'COD_VERIFIED',
          'PROCESSED',
          'ACCEPTED',
        ].contains(status)
          ? _zapGreen
          : const Color(0xFF8A5B14);
  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
        decoration: BoxDecoration(
          color: tone == const Color(0xFF8A5B14)
              ? _zapYellowSoft
              : tone.withValues(alpha: .1),
          borderRadius: BorderRadius.circular(999),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 6,
              height: 6,
              decoration: BoxDecoration(color: tone, shape: BoxShape.circle),
            ),
            const SizedBox(width: 6),
            Text(
              label(status),
              style: TextStyle(
                color: tone,
                fontSize: 11,
                fontWeight: FontWeight.w800,
              ),
            ),
          ],
        ),
      );
}

class ProfilePage extends StatelessWidget {
  const ProfilePage({super.key});
  @override
  Widget build(BuildContext c) {
    final s = CustomerScope.of(c);
    return ColoredBox(
      color: _zapBg,
      child: ListView(
        padding: const EdgeInsets.fromLTRB(16, 16, 16, 28),
        children: [
          const Text('Built around you.', style: _zapTitle),
          const SizedBox(height: 16),
          _ZapCard(
            child: Row(
              children: [
                const CircleAvatar(
                  radius: 26,
                  backgroundColor: _zapYellowSoft,
                  child: Icon(Icons.person_outline, color: ink, size: 28),
                ),
                const SizedBox(width: 15),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        s.signedIn
                            ? field(s.user!, 'displayName', 'Your account')
                            : 'Welcome to Splyzo',
                        style: const TextStyle(
                          fontWeight: FontWeight.w800,
                          fontSize: 18,
                        ),
                      ),
                      Text(
                        s.signedIn
                            ? 'Your materials. Your projects.'
                            : 'A better way to build.',
                        style: const TextStyle(color: muted, fontSize: 12),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          if (!s.signedIn) ...[
            const SizedBox(height: 15),
            _ZapActionButton(
              'Sign in securely',
              () async => push(c, const SplyzoReferenceAuthScreen()),
            ),
            const SizedBox(height: 8),
            _ZapActionButton(
              'Create account',
              () async =>
                  push(c, const SplyzoReferenceAuthScreen(signUp: true)),
              tonal: true,
            ),
          ],
          const _ZapSection('Your workspace'),
          _ZapCard(
            padding: 6,
            child: Column(
              children: [
                _tile(
                  c,
                  Icons.location_on_outlined,
                  'Delivery addresses',
                  const AddressesPage(),
                ),
                _tile(
                  c,
                  Icons.business_outlined,
                  'Projects & construction sites',
                  const ProjectsPage(),
                ),
                _tile(
                  c,
                  Icons.request_quote_outlined,
                  'Bulk quotations',
                  const RfqsPage(),
                ),
                _tile(
                  c,
                  Icons.lightbulb_outline,
                  'My product suggestions',
                  const SuggestionsPage(),
                ),
                _tile(
                  c,
                  Icons.favorite_border,
                  'Saved supplier offers',
                  const WishlistPage(),
                ),
                _tile(
                  c,
                  Icons.notifications_none,
                  'Notifications',
                  const NotificationsPage(),
                ),
              ],
            ),
          ),
          const _ZapSection('Here to help'),
          _ZapCard(
            padding: 6,
            child: Column(
              children: [
                _tile(
                  c,
                  Icons.support_agent,
                  'Help & support',
                  const SupportPage(),
                ),
                _tile(
                  c,
                  Icons.policy_outlined,
                  'Return & refund policy',
                  const ContentPage(
                    'return-refund-policy',
                    'Return & refund policy',
                  ),
                ),
                _tile(
                  c,
                  Icons.privacy_tip_outlined,
                  'Privacy policy',
                  const ContentPage('privacy-policy', 'Privacy policy'),
                ),
              ],
            ),
          ),
          if (s.signedIn) ...[
            const SizedBox(height: 22),
            _ZapActionButton('Sign out', () async {
              if (await confirm(
                c,
                'Sign out?',
                'Your saved orders and sites remain securely in your account.',
              )) {
                await s.signOut();
              }
            }, tonal: true),
          ],
          const SizedBox(height: 25),
          const Text(
            'SPLYZO · MATERIALS FOR WHAT’S NEXT',
            textAlign: TextAlign.center,
            style: TextStyle(color: muted, fontSize: 9, letterSpacing: 1),
          ),
        ],
      ),
    );
  }

  Widget _tile(BuildContext c, IconData icon, String text, Widget page) =>
      ListTile(
        contentPadding: const EdgeInsets.symmetric(horizontal: 10, vertical: 2),
        leading: Container(
          padding: const EdgeInsets.all(8),
          decoration: BoxDecoration(
            color: _zapYellowSoft,
            borderRadius: BorderRadius.circular(10),
          ),
          child: Icon(icon, color: ink, size: 19),
        ),
        title: Text(
          text,
          style: const TextStyle(
            fontSize: 14,
            fontWeight: FontWeight.w700,
            color: ink,
          ),
        ),
        trailing: const Icon(Icons.chevron_right, size: 19, color: muted),
        onTap: () => push(c, page),
      );
}

class AddressesPage extends StatelessWidget {
  const AddressesPage({super.key, this.returnOnSelection = false});
  final bool returnOnSelection;
  @override
  Widget build(BuildContext c) {
    final s = CustomerScope.of(c);
    return Scaffold(
      backgroundColor: _zapBg,
      appBar: AppBar(title: const Text('Delivery addresses')),
      body: SignedIn(
        child: RemotePage<List<Data>>(
          load: s.api.addresses,
          builder: (list, reload) => ListView(
            padding: const EdgeInsets.fromLTRB(16, 16, 16, 28),
            children: [
              const Text('Deliver to the right place.', style: _zapTitle),
              const SizedBox(height: 16),
              if (list.isEmpty)
                const _ZapEmpty(
                  'Where are you building?',
                  'Save an address to check supplier coverage and delivery.',
                ),
              ...list.map(
                (a) => Padding(
                  padding: const EdgeInsets.only(bottom: 12),
                  child: _ZapCard(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Expanded(
                              child: Text(
                                field(a, 'label'),
                                style: const TextStyle(
                                  fontWeight: FontWeight.w800,
                                  fontSize: 16,
                                  color: ink,
                                ),
                              ),
                            ),
                            if (a['isDefault'] == true)
                              const _ZapStatusPill('DEFAULT'),
                          ],
                        ),
                        const SizedBox(height: 12),
                        Text(addressText(a)),
                        Text(
                          field(a, 'phoneE164'),
                          style: const TextStyle(color: muted, fontSize: 12),
                        ),
                        const SizedBox(height: 14),
                        Wrap(
                          spacing: 8,
                          runSpacing: 8,
                          children: [
                            _ZapActionButton(
                              s.address?['id'] == a['id']
                                  ? 'Selected'
                                  : 'Deliver here',
                              () async {
                                s.chooseAddress(a);
                                notice(c, 'Delivery site selected');
                                if (returnOnSelection && c.mounted) {
                                  Navigator.pop(c);
                                }
                              },
                            ),
                            _ZapActionButton('Edit', () async {
                              await Navigator.push(
                                c,
                                MaterialPageRoute(
                                  builder: (_) => AddressEditor(address: a),
                                ),
                              );
                              reload();
                            }, tonal: true),
                            IconButton(
                              tooltip: 'Delete address',
                              onPressed: () async {
                                if (!await confirm(
                                  c,
                                  'Delete this address?',
                                  'Existing orders retain their delivery details.',
                                )) {
                                  return;
                                }
                                try {
                                  await s.api.call(
                                    '/api/v2/me/addresses/${a['id']}',
                                    method: 'DELETE',
                                  );
                                  if (s.address?['id'] == a['id']) {
                                    s.chooseAddress(null);
                                  }
                                  reload();
                                } catch (e) {
                                  if (c.mounted) {
                                    notice(
                                      c,
                                      e is CustomerProblem
                                          ? e.message
                                          : 'Unable to delete address.',
                                    );
                                  }
                                }
                              },
                              icon: const Icon(Icons.delete_outline),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                ),
              ),
              const SizedBox(height: 12),
              _ZapActionButton('Add a delivery address', () async {
                await Navigator.push(
                  c,
                  MaterialPageRoute(builder: (_) => const AddressEditor()),
                );
                reload();
              }, icon: Icons.add),
            ],
          ),
        ),
      ),
    );
  }
}

String indianMobileDigits(String input) {
  final compact = input.replaceAll(RegExp(r'[\s()-]'), '');
  return compact.replaceFirst(RegExp(r'^(?:\+91|91|0)(?=\d{10}$)'), '');
}

class AddressEditor extends StatefulWidget {
  const AddressEditor({super.key, this.address, this.initialLocation});
  final Data? address, initialLocation;
  @override
  State<AddressEditor> createState() => _AddressEditorState();
}

class _AddressEditorState extends State<AddressEditor> {
  final form = GlobalKey<FormState>();
  final controls = <String, TextEditingController>{};
  String? city;
  bool defaultAddress = false;
  @override
  void initState() {
    super.initState();
    for (final k in [
      'label',
      'recipientName',
      'phoneE164',
      'line1',
      'line2',
      'locality',
      'postalCode',
    ]) {
      final value = field(widget.address ?? widget.initialLocation ?? {}, k);
      controls[k] = TextEditingController(
        text: k == 'phoneE164'
            ? value.replaceFirst(RegExp(r'^\+91(?=\d{10}$)'), '')
            : value,
      );
    }
    city = (widget.address ?? widget.initialLocation)?['cityId']?.toString();
    defaultAddress = widget.address?['isDefault'] == true;
  }

  @override
  void dispose() {
    for (final c in controls.values) {
      c.dispose();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext c) {
    final s = CustomerScope.of(c);
    return RemotePage<List<Data>>(
      title: widget.address == null ? 'New delivery address' : 'Edit address',
      load: () async => rows(
        await s.api.call('/api/v2/delivery/cities', authenticated: false),
      ),
      builder: (cities, reload) => Form(
        key: form,
        autovalidateMode: AutovalidateMode.onUserInteraction,
        child: SingleChildScrollView(
          keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
          padding: const EdgeInsets.fromLTRB(16, 16, 16, 28),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const Text('Where should we deliver?', style: _zapTitle),
              const SizedBox(height: 8),
              const Text(
                'Add the site address and a contact for the delivery.',
                style: TextStyle(color: muted),
              ),
              const SizedBox(height: 20),
              DropdownButtonFormField<String>(
                initialValue: cities.any((e) => e['id'] == city) ? city : null,
                isExpanded: true,
                decoration: const InputDecoration(
                  label: RequiredLabel('Delivery city'),
                ),
                items: cities
                    .map(
                      (a) => DropdownMenuItem(
                        value: field(a, 'id'),
                        child: Text(field(a, 'name')),
                      ),
                    )
                    .toList(),
                onChanged: (v) => city = v,
                validator: (v) =>
                    v == null ? 'Choose an active delivery city' : null,
              ),
              if (cities.isEmpty)
                const Padding(
                  padding: EdgeInsets.all(12),
                  child: Text(
                    'Delivery is not available in any city yet. Please contact support.',
                  ),
                ),
              const SizedBox(height: 14),
              ...controls.entries.map(
                (e) => Padding(
                  padding: const EdgeInsets.only(bottom: 14),
                  child: TextFormField(
                    controller: e.value,
                    textInputAction: e.key == 'postalCode'
                        ? TextInputAction.done
                        : TextInputAction.next,
                    textCapitalization:
                        const ['phoneE164', 'postalCode'].contains(e.key)
                            ? TextCapitalization.none
                            : TextCapitalization.words,
                    keyboardType: e.key == 'postalCode'
                        ? TextInputType.number
                        : e.key == 'phoneE164'
                            ? TextInputType.phone
                            : TextInputType.streetAddress,
                    decoration: InputDecoration(
                      label: e.key == 'line2'
                          ? const Text('Landmark (optional)')
                          : RequiredLabel(
                              const {
                                'label': 'Address label',
                                'recipientName': 'Recipient name',
                                'phoneE164': 'Mobile number',
                                'line1': 'Building, plot or street',
                                'locality': 'Area or locality',
                                'postalCode': 'PIN code',
                              }[e.key]!,
                            ),
                      prefixText: e.key == 'phoneE164' ? '+91  ' : null,
                      floatingLabelBehavior: FloatingLabelBehavior.always,
                      hintText: const {
                        'label': 'e.g. New home',
                        'phoneE164': '10-digit number',
                        'postalCode': '6-digit PIN code',
                      }[e.key],
                    ),
                    validator: (value) {
                      final v = value?.trim() ?? '';
                      if (e.key == 'line2') return null;
                      if (v.isEmpty) return 'This field is required';
                      if (e.key == 'postalCode' &&
                          !RegExp(r'^\d{6}$').hasMatch(v)) {
                        return 'Enter a 6-digit PIN code';
                      }
                      if (e.key == 'phoneE164' &&
                          !RegExp(r'^[6-9]\d{9}$')
                              .hasMatch(indianMobileDigits(v))) {
                        return 'Enter a valid 10-digit mobile number';
                      }
                      return null;
                    },
                  ),
                ),
              ),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('Default delivery address'),
                value: defaultAddress,
                onChanged: (v) => setState(() => defaultAddress = v),
              ),
              const SizedBox(height: 14),
              _ZapActionButton('Save address', () async {
                if (!form.currentState!.validate()) return;
                final body = <String, dynamic>{
                  'cityId': city,
                  'isDefault': defaultAddress,
                  for (final e in controls.entries)
                    if (e.key != 'phoneE164' && e.value.text.trim().isNotEmpty)
                      e.key: e.value.text.trim(),
                  'phoneE164':
                      '+91${indianMobileDigits(controls['phoneE164']!.text)}',
                };
                final id = widget.address?['id'];
                final requestedEpoch = s.epoch;
                final result = object(
                  await s.api.call(
                    '/api/v2/me/addresses${id == null ? '' : '/$id'}',
                    method: id == null ? 'POST' : 'PATCH',
                    body: body,
                  ),
                );
                if (!c.mounted || !s.signedIn || s.epoch != requestedEpoch) {
                  return;
                }
                if (field(result, 'id').isEmpty) {
                  throw const CustomerProblem(
                    'Could not confirm the saved address.',
                  );
                }
                s.chooseAddress(result);
                Navigator.pop(c);
              }),
              const SizedBox(height: 20),
            ],
          ),
        ),
      ),
    );
  }
}

class WishlistPage extends StatelessWidget {
  const WishlistPage({super.key});
  @override
  Widget build(BuildContext c) {
    final s = CustomerScope.of(c);
    return Scaffold(
      backgroundColor: _zapBg,
      appBar: AppBar(title: const Text('Saved supplier offers')),
      body: SignedIn(
        child: RemotePage<List<Data>>(
          load: () async => rows(await s.api.call('/api/v2/me/wishlist')),
          builder: (list, reload) => ListView(
            padding: const EdgeInsets.fromLTRB(16, 16, 16, 28),
            children: [
              if (list.isEmpty)
                const _ZapEmpty(
                  'Save a little inspiration',
                  'Tap the heart on a supplier offer to find it here.',
                ),
              ...list.map(
                (p) => Padding(
                  padding: const EdgeInsets.only(bottom: 14),
                  child: _ZapCard(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          field(p, 'productName'),
                          style: const TextStyle(
                            fontSize: 18,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                        Text(
                          field(p, 'supplierName'),
                          style: const TextStyle(color: muted),
                        ),
                        const SizedBox(height: 10),
                        Text('${price(p['unitPrice'])} / ${p['unitCode']}'),
                        const SizedBox(height: 14),
                        _ZapActionButton(
                          p['available'] == true
                              ? 'Review latest supplier offers'
                              : 'Check availability',
                          () async => push(
                            c,
                            ProductPage({
                              'id': p['productId'],
                              'name': p['productName'],
                            }, initialOfferId: p['listingId']?.toString()),
                          ),
                        ),
                        TextButton(
                          onPressed: () async {
                            try {
                              await s.api.call(
                                '/api/v2/me/wishlist/${p['listingId']}',
                                method: 'DELETE',
                              );
                              reload();
                            } catch (e) {
                              if (c.mounted) {
                                notice(c, 'Unable to remove saved offer.');
                              }
                            }
                          },
                          child: const Text('Remove saved offer'),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class NotificationsPage extends StatefulWidget {
  const NotificationsPage({super.key});
  @override
  State<NotificationsPage> createState() => _NotificationsPageState();
}

class _NotificationsPageState extends State<NotificationsPage> {
  String? cursor;
  final items = <Data>[];
  @override
  Widget build(BuildContext c) {
    final s = CustomerScope.of(c);
    return Scaffold(
      backgroundColor: _zapBg,
      appBar: AppBar(title: const Text('Notifications')),
      body: SignedIn(
        child: RemotePage<Data>(
          beforeRefresh: () => cursor = null,
          load: () async {
            final requestedCursor = cursor;
            final p = object(
              await s.api.call(
                '/api/v2/me/notifications',
                query: {if (requestedCursor != null) 'cursor': requestedCursor},
              ),
            );
            if (requestedCursor == null) items.clear();
            for (final i in rows(p)) {
              if (!items.any((x) => x['id'] == i['id'])) items.add(i);
            }
            return p;
          },
          builder: (p, reload) => ListView(
            padding: const EdgeInsets.fromLTRB(16, 16, 16, 28),
            children: [
              if (items.isEmpty)
                const _ZapEmpty(
                  'You’re all caught up',
                  'Order and supplier updates will appear here.',
                ),
              ...items.map(
                (n) => Padding(
                  padding: const EdgeInsets.only(bottom: 12),
                  child: _ZapCard(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          field(n, 'title'),
                          style: const TextStyle(fontWeight: FontWeight.w800),
                        ),
                        const SizedBox(height: 8),
                        Text(
                          field(n, 'body'),
                          style: const TextStyle(color: muted, fontSize: 12),
                        ),
                        const SizedBox(height: 12),
                        _ZapActionButton(
                          n['readAt'] == null ? 'Mark as read' : 'Read',
                          n['readAt'] != null
                              ? null
                              : () async {
                                  await s.api.call(
                                    '/api/v2/me/notifications/${n['id']}/read',
                                    method: 'POST',
                                    body: {},
                                  );
                                  setState(
                                    () => n['readAt'] =
                                        DateTime.now().toIso8601String(),
                                  );
                                },
                          tonal: true,
                        ),
                        if (field(
                          object(n['payload']),
                          'sourcingRequestId',
                        ).isNotEmpty)
                          TextButton(
                            onPressed: () => push(
                              c,
                              SuggestionDetailPage(
                                field(
                                  object(n['payload']),
                                  'sourcingRequestId',
                                ),
                              ),
                            ),
                            child: const Text('View suggestion'),
                          ),
                        if (object(n['payload'])['orderId'] != null)
                          TextButton(
                            onPressed: () => push(
                              c,
                              OrderPage(field(object(n['payload']), 'orderId')),
                            ),
                            child: const Text('View order'),
                          ),
                      ],
                    ),
                  ),
                ),
              ),
              if (p['nextCursor'] != null)
                OutlinedButton(
                  style: OutlinedButton.styleFrom(
                    backgroundColor: Colors.white,
                    foregroundColor: ink,
                    side: const BorderSide(color: ink, width: 1.2),
                    minimumSize: const Size(0, 50),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12),
                    ),
                  ),
                  onPressed: () {
                    cursor = field(p, 'nextCursor');
                    reload();
                  },
                  child: const Text('Load earlier updates'),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

class SupportPage extends StatelessWidget {
  const SupportPage({super.key, this.orderId});
  final String? orderId;
  @override
  Widget build(BuildContext c) {
    final s = CustomerScope.of(c);
    return Scaffold(
      backgroundColor: _zapBg,
      appBar: AppBar(title: const Text('Help & support')),
      body: SignedIn(
        child: RemotePage<List<Data>>(
          load: () async => rows(
            await s.api.call(
              '/api/v2/support/cases',
              query: {if (orderId != null) 'orderId': orderId!},
            ),
          ),
          builder: (list, reload) => ListView(
            padding: const EdgeInsets.fromLTRB(16, 16, 16, 28),
            children: [
              const Text('Let’s sort it out.', style: _zapTitle),
              const SizedBox(height: 12),
              const Text(
                'Send a message to our support team and keep every update together.',
                style: TextStyle(color: muted),
              ),
              const SizedBox(height: 22),
              _ZapActionButton('Create a support request', () async {
                await Navigator.push(
                  c,
                  MaterialPageRoute(
                    builder: (_) => NewSupportPage(orderId: orderId),
                  ),
                );
                reload();
              }, icon: Icons.add),
              const _ZapSection('Your conversations'),
              if (list.isEmpty)
                const _ZapEmpty(
                  'No support requests',
                  'We’re here whenever you need a hand.',
                ),
              ...list
                  .where((p) => orderId == null || p['orderId'] == orderId)
                  .map(
                    (p) => Padding(
                      padding: const EdgeInsets.only(bottom: 12),
                      child: _ZapCard(
                        padding: 5,
                        child: ListTile(
                          title: Text(field(p, 'subject')),
                          subtitle: Text(
                            '${p['publicNumber']} · ${label(p['status'])}',
                          ),
                          trailing: const Icon(Icons.chevron_right),
                          onTap: () =>
                              push(c, ConversationPage(field(p, 'id'))),
                        ),
                      ),
                    ),
                  ),
            ],
          ),
        ),
      ),
    );
  }
}

class NewSupportPage extends StatefulWidget {
  const NewSupportPage({super.key, this.orderId});
  final String? orderId;
  @override
  State<NewSupportPage> createState() => _NewSupportPageState();
}

class _NewSupportPageState extends State<NewSupportPage> {
  final subject = TextEditingController(), message = TextEditingController();
  final key = requestKey();
  @override
  void dispose() {
    subject.dispose();
    message.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext c) {
    final api = CustomerScope.of(c).api;
    return Scaffold(
      backgroundColor: _zapBg,
      appBar: AppBar(title: const Text('New support request')),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 16, 16, 28),
        children: [
          TextField(
            controller: subject,
            maxLength: 250,
            decoration: const InputDecoration(
              label: RequiredLabel('Subject (8+ characters)'),
            ),
          ),
          const SizedBox(height: 16),
          TextField(
            controller: message,
            maxLines: 6,
            maxLength: 3000,
            decoration: const InputDecoration(
              label: RequiredLabel('Tell us how we can help (8+ characters)'),
            ),
          ),
          const SizedBox(height: 20),
          _ZapActionButton('Send request', () async {
            if (subject.text.trim().length < 8 ||
                message.text.trim().length < 8) {
              throw const CustomerProblem(
                'Please add a subject and message of at least 8 characters each.',
              );
            }
            final result = object(
              await api.call(
                '/api/v2/support/cases',
                method: 'POST',
                key: key,
                body: {
                  if (widget.orderId != null) 'orderId': widget.orderId,
                  'subject': subject.text.trim(),
                  'message': message.text.trim(),
                },
              ),
            );
            if (c.mounted) {
              Navigator.of(c).pushReplacement(
                MaterialPageRoute(
                  builder: (_) => ConversationPage(field(result, 'id')),
                ),
              );
            }
          }),
        ],
      ),
    );
  }
}

class ConversationPage extends StatefulWidget {
  const ConversationPage(this.id, {super.key});
  final String id;
  @override
  State<ConversationPage> createState() => _ConversationPageState();
}

class _ConversationPageState extends State<ConversationPage> {
  final text = TextEditingController();
  final older = <Data>[];
  String? earlierCursor;
  bool loadedEarlier = false, loadingEarlier = false;
  @override
  void dispose() {
    text.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext c) {
    final s = CustomerScope.of(c);
    return RemotePage<Data>(
      title: 'Support conversation',
      load: () async =>
          object(await s.api.call('/api/v2/support/cases/${widget.id}')),
      builder: (p, reload) => ListView(
        padding: const EdgeInsets.fromLTRB(16, 16, 16, 28),
        children: [
          Text(field(p, 'subject'), style: Theme.of(c).textTheme.headlineSmall),
          const SizedBox(height: 10),
          Align(
            alignment: Alignment.centerLeft,
            child: _ZapStatusPill(field(p, 'status')),
          ),
          const SizedBox(height: 20),
          if ((loadedEarlier ? earlierCursor : p['previousCursor']) != null)
            _ZapActionButton(
              loadingEarlier
                  ? 'Loading earlier messages…'
                  : 'Load earlier messages',
              loadingEarlier
                  ? null
                  : () async {
                      final cursor = loadedEarlier
                          ? earlierCursor
                          : field(p, 'previousCursor');
                      if (cursor == null || cursor.isEmpty) return;
                      final epoch = s.epoch;
                      setState(() => loadingEarlier = true);
                      try {
                        final page = object(
                          await s.api.call(
                            '/api/v2/support/cases/${widget.id}?before=${Uri.encodeQueryComponent(cursor)}',
                          ),
                        );
                        if (!mounted || s.epoch != epoch) return;
                        if (field(page, 'id') != widget.id) {
                          throw const CustomerProblem(
                            'Could not verify the conversation.',
                          );
                        }
                        setState(() {
                          final seen = older.map((m) => m['id']).toSet();
                          older.insertAll(
                            0,
                            rows(page['messages']).where(
                              (m) => m['internal'] != true && seen.add(m['id']),
                            ),
                          );
                          earlierCursor = page['previousCursor']?.toString();
                          loadedEarlier = true;
                        });
                      } finally {
                        if (mounted) setState(() => loadingEarlier = false);
                      }
                    },
              tonal: true,
            ),
          ...[
            ...older.where(
              (m) => !rows(p['messages'])
                  .any((current) => current['id'] == m['id']),
            ),
            ...rows(p['messages']),
          ].map(
            (m) => Padding(
              padding: const EdgeInsets.only(bottom: 12),
              child: _ZapCard(
                color: m['authorId'] == s.user?['id']
                    ? _zapYellowSoft
                    : Colors.white,
                child: Text(field(m, 'body')),
              ),
            ),
          ),
          if (p['status'] != 'CLOSED') ...[
            const SizedBox(height: 15),
            TextField(
              controller: text,
              maxLines: 3,
              maxLength: 3000,
              decoration: const InputDecoration(
                label: RequiredLabel('Your reply'),
              ),
            ),
            const SizedBox(height: 12),
            _ZapActionButton('Send reply', () async {
              if (text.text.trim().length < 2) {
                throw const CustomerProblem('Enter a message.');
              }
              await s.api.call(
                '/api/v2/support/cases/${widget.id}/messages',
                method: 'POST',
                body: {'message': text.text.trim()},
              );
              if (!mounted) return;
              text.clear();
              setState(() {
                older.clear();
                earlierCursor = null;
                loadedEarlier = false;
              });
              reload();
            }),
          ],
        ],
      ),
    );
  }
}

class ContentPage extends StatelessWidget {
  const ContentPage(this.slug, this.title, {super.key});
  final String slug, title;
  @override
  Widget build(BuildContext c) {
    final api = CustomerScope.of(c).api;
    return RemotePage<Data>(
      title: title,
      retainDuringRefresh: true,
      load: () async {
        try {
          final page = object(
            await api.call('/api/v2/content/$slug', authenticated: false),
          );
          if (field(page, 'slug') != slug ||
              field(page, 'body').trim().isEmpty) {
            throw const CustomerProblem(
              'The published policy could not be read. Please try again.',
            );
          }
          return page;
        } on CustomerProblem catch (error) {
          if (error.status == 404) return {'unavailable': true};
          rethrow;
        }
      },
      builder: (p, reload) => ListView(
        padding: const EdgeInsets.fromLTRB(20, 20, 20, 32),
        physics: const AlwaysScrollableScrollPhysics(),
        children: [
          if (p['unavailable'] == true)
            _ZapEmpty(
              'Policy unavailable',
              'The published policy could not be found. Refresh to check again or contact support for the current terms.',
              icon: Icons.description_outlined,
              action: _ZapActionButton('Retry', reload),
            )
          else
            _ZapCard(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Icon(Icons.description_outlined, color: ink, size: 28),
                  const SizedBox(height: 14),
                  SelectableText(
                    field(p, 'title', title),
                    style: Theme.of(c).textTheme.headlineSmall,
                  ),
                  if (p['version'] != null || p['updatedAt'] != null) ...[
                    const SizedBox(height: 8),
                    Text(
                      [
                        if (p['version'] != null) 'Version ${p['version']}',
                        if (p['updatedAt'] != null)
                          'Updated ${field(p, 'updatedAt').split('T').first}',
                      ].join(' · '),
                      style: const TextStyle(color: muted, fontSize: 12),
                    ),
                  ],
                  const SizedBox(height: 16),
                  const Divider(),
                  const SizedBox(height: 12),
                  SelectableText(
                    field(p, 'body'),
                    style: const TextStyle(height: 1.8),
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }
}

Future<List<Data>> _workspacePages(CustomerApi api, String path) async {
  final items = <Data>[];
  final seen = <String>{};
  String? cursor;
  do {
    final result = object(
      await api.call(path, query: {if (cursor != null) 'cursor': cursor}),
    );
    if (result['items'] is! List) {
      throw const CustomerProblem('Could not read your project or site list.');
    }
    items.addAll(rows(result));
    cursor = result['nextCursor']?.toString();
    if (cursor != null && (cursor.isEmpty || !seen.add(cursor))) {
      throw const CustomerProblem('Could not load all records. Please retry.');
    }
  } while (cursor != null);
  return items;
}

class ProjectsPage extends StatelessWidget {
  const ProjectsPage({super.key});
  @override
  Widget build(BuildContext c) {
    final s = CustomerScope.of(c);
    return Scaffold(
      backgroundColor: _zapBg,
      appBar: AppBar(title: const Text('Projects & sites')),
      body: SignedIn(
        child: RemotePage<Data>(
          key: ValueKey(s.epoch),
          load: () async {
            final epoch = s.epoch;
            final result = await Future.wait([
              _workspacePages(s.api, '/api/v2/me/projects'),
              _workspacePages(s.api, '/api/v2/me/sites'),
              s.api.addresses(),
            ]);
            if (epoch != s.epoch) {
              throw const CustomerProblem(
                'Your session changed. Refresh to continue.',
              );
            }
            return {
              'projects': result[0],
              'sites': result[1],
              'addresses': result[2],
            };
          },
          builder: (data, reload) {
            final projects = rows(data['projects']);
            final sites = rows(data['sites']);
            final addresses = {
              for (final a in rows(data['addresses'])) field(a, 'id'): a,
            };
            final projectIds = projects.map((p) => field(p, 'id')).toSet();
            final independent = sites
                .where((site) => !projectIds.contains(site['projectId']))
                .toList();
            final epoch = s.epoch;
            Future<void> openSite({Data? site, String? projectId}) async {
              await Navigator.of(c).push(
                MaterialPageRoute(
                  builder: (_) => NewSitePage(
                    projects: projects,
                    site: site,
                    initialProjectId: projectId,
                  ),
                ),
              );
              if (c.mounted && epoch == s.epoch) await reload();
            }

            Future<void> openProject([Data? project]) async {
              await Navigator.of(c).push(
                MaterialPageRoute(
                  builder: (_) => _ProjectEditor(project: project),
                ),
              );
              if (c.mounted && epoch == s.epoch) await reload();
            }

            Future<void> archive(Data record, bool project) async {
              if (!await confirm(
                c,
                project ? 'Archive this project?' : 'Deactivate this site?',
                project
                    ? 'Its sites and past orders are preserved. Sites linked to an archived project cannot be selected at checkout.'
                    : 'Past orders are preserved. This site will no longer appear at checkout.',
              )) {
                return;
              }
              if (!c.mounted || epoch != s.epoch) return;
              await s.api.call(
                '/api/v2/me/${project ? 'projects' : 'sites'}/${field(record, 'id')}',
                method: 'DELETE',
              );
              if (c.mounted && epoch == s.epoch) await reload();
            }

            Widget siteTile(Data site, Data? project) {
              final active = site['active'] == true;
              final address = addresses[site['addressId']];
              final available =
                  site['addressAvailable'] != false && address != null;
              final projectActive = project == null
                  ? site['projectId'] == null
                  : project['status'] == 'ACTIVE';
              return Padding(
                padding: const EdgeInsets.only(top: 10),
                child: Container(
                  key: ValueKey('workspace-site-${site['id']}'),
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: _zapBg,
                    border: Border.all(color: _zapBorder),
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          const Icon(
                            Icons.location_on_outlined,
                            color: ink,
                            size: 20,
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              field(site, 'name'),
                              style: const TextStyle(
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 8),
                      if (available)
                        Text(
                          [
                            field(address, 'label'),
                            field(address, 'line1'),
                            field(address, 'locality'),
                            field(address, 'cityName'),
                            field(address, 'postalCode'),
                          ].where((v) => v.isNotEmpty).join(', '),
                          style: const TextStyle(color: muted, fontSize: 12),
                        )
                      else
                        const Text(
                          'Delivery address unavailable. Relink an address before checkout.',
                          style: TextStyle(color: muted, fontSize: 12),
                        ),
                      const SizedBox(height: 8),
                      Wrap(
                        spacing: 8,
                        runSpacing: 4,
                        children: [
                          _ZapStatusPill(active ? 'ACTIVE' : 'ARCHIVED'),
                          Text(
                            !active
                                ? 'Not available at checkout'
                                : !available
                                    ? 'Address needs attention'
                                    : !projectActive
                                        ? 'Project not active'
                                        : 'Available at checkout',
                            style: const TextStyle(color: muted, fontSize: 12),
                          ),
                        ],
                      ),
                      if (field(site, 'accessNotes').isNotEmpty) ...[
                        const SizedBox(height: 8),
                        Text(
                          field(site, 'accessNotes'),
                          style: const TextStyle(color: muted, fontSize: 12),
                        ),
                      ],
                      Wrap(
                        spacing: 8,
                        children: [
                          TextButton(
                            onPressed: () => openSite(site: site),
                            child: Text(
                              !available ? 'Relink address' : 'Edit site',
                            ),
                          ),
                          if (active)
                            _ZapActionButton(
                              'Deactivate site',
                              () => archive(site, false),
                              tonal: true,
                            ),
                        ],
                      ),
                    ],
                  ),
                ),
              );
            }

            return ListView(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 32),
              physics: const AlwaysScrollableScrollPhysics(),
              children: [
                _ZapCard(
                  color: ink,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Icon(
                        Icons.apartment_rounded,
                        color: _zapYellow,
                        size: 30,
                      ),
                      const SizedBox(height: 12),
                      Text(
                        'Every site, organised.',
                        style: Theme.of(c).textTheme.headlineSmall?.copyWith(
                              color: Colors.white,
                              fontWeight: FontWeight.w800,
                            ),
                      ),
                      const SizedBox(height: 8),
                      const Text(
                        'Group your construction sites under a project, then link material orders to the right delivery location at checkout.',
                        style: TextStyle(color: Colors.white70),
                      ),
                      const SizedBox(height: 16),
                      Wrap(
                        spacing: 20,
                        runSpacing: 10,
                        children: [
                          Text(
                            '${projects.where((p) => p['status'] == 'ACTIVE').length} active projects',
                            style: const TextStyle(
                              color: Colors.white,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                          Text(
                            '${sites.where((p) => p['active'] == true).length} active sites',
                            style: const TextStyle(
                              color: Colors.white,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 16),
                _ZapActionButton(
                  'Create a project',
                  () => openProject(),
                  icon: Icons.add,
                ),
                if (projects.isEmpty)
                  const Padding(
                    padding: EdgeInsets.symmetric(vertical: 12),
                    child: Text(
                      '1. Name your project.  2. Add a delivery site.  3. Select the site at checkout. Projects and sites are optional.',
                      style: TextStyle(color: muted),
                    ),
                  ),
                const _ZapSection('Your projects'),
                if (projects.isEmpty)
                  const _ZapEmpty(
                    'Start your first project',
                    'Keep your materials organised by build or location.',
                  ),
                for (final project in projects)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 12),
                    child: _ZapCard(
                      key: ValueKey('workspace-project-${project['id']}'),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              const Icon(Icons.folder_outlined, color: ink),
                              const SizedBox(width: 10),
                              Expanded(
                                child: Text(
                                  field(project, 'name'),
                                  style: Theme.of(c)
                                      .textTheme
                                      .titleMedium
                                      ?.copyWith(fontWeight: FontWeight.w800),
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 8),
                          Wrap(
                            spacing: 10,
                            runSpacing: 4,
                            children: [
                              _ZapStatusPill(field(project, 'status')),
                              Text(
                                '${sites.where((site) => site['projectId'] == project['id']).length} sites',
                                style: const TextStyle(color: muted),
                              ),
                            ],
                          ),
                          if (field(project, 'reference').isNotEmpty)
                            Text(
                              field(project, 'reference'),
                              style: const TextStyle(color: muted),
                            ),
                          for (final site in sites.where(
                            (site) => site['projectId'] == project['id'],
                          ))
                            siteTile(site, project),
                          const SizedBox(height: 8),
                          Wrap(
                            spacing: 8,
                            runSpacing: 8,
                            children: [
                              if (project['status'] == 'ACTIVE')
                                _ZapActionButton(
                                  'Add site',
                                  () =>
                                      openSite(projectId: field(project, 'id')),
                                  icon: Icons.add,
                                  tonal: true,
                                ),
                              TextButton(
                                onPressed: () => openProject(project),
                                child: const Text('Edit project'),
                              ),
                              if (project['status'] != 'ARCHIVED')
                                _ZapActionButton(
                                  'Archive project',
                                  () => archive(project, true),
                                  tonal: true,
                                ),
                            ],
                          ),
                        ],
                      ),
                    ),
                  ),
                const _ZapSection('Independent sites'),
                if (independent.isEmpty)
                  const Text(
                    'Sites without a project appear here. You can shop without creating a project.',
                    style: TextStyle(color: muted),
                  ),
                for (final site in independent) siteTile(site, null),
                const SizedBox(height: 16),
                _ZapActionButton(
                  'Add a construction site',
                  () => openSite(),
                  icon: Icons.add,
                  tonal: true,
                ),
              ],
            );
          },
        ),
      ),
    );
  }
}

class _ProjectEditor extends StatefulWidget {
  const _ProjectEditor({this.project});
  final Data? project;
  @override
  State<_ProjectEditor> createState() => _ProjectEditorState();
}

class _ProjectEditorState extends State<_ProjectEditor> {
  late final name = TextEditingController(
    text: field(widget.project ?? {}, 'name'),
  );
  late final reference = TextEditingController(
    text: field(widget.project ?? {}, 'reference'),
  );
  late String status = field(widget.project ?? {}, 'status', 'ACTIVE');
  int? _epoch;
  @override
  void dispose() {
    name.dispose();
    reference.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext c) {
    final s = CustomerScope.of(c);
    final epoch = _epoch ??= s.epoch;
    final existing = widget.project;
    return Scaffold(
      backgroundColor: _zapBg,
      appBar: AppBar(
        title: Text(existing == null ? 'New project' : 'Edit project'),
      ),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.all(20),
          children: [
            Text(
              existing == null ? 'Start with a name' : 'Manage your project',
              style: Theme.of(c).textTheme.headlineSmall,
            ),
            const SizedBox(height: 8),
            const Text(
              'Keep related delivery locations together. Your previous orders are not changed.',
              style: TextStyle(color: muted),
            ),
            const SizedBox(height: 20),
            TextField(
              controller: name,
              maxLength: 200,
              decoration: const InputDecoration(
                label: RequiredLabel('Project name'),
                hintText: 'e.g. Home renovation',
              ),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: reference,
              maxLength: 100,
              decoration: const InputDecoration(
                labelText: 'Reference (optional)',
              ),
            ),
            if (existing != null) ...[
              const SizedBox(height: 12),
              DropdownButtonFormField<String>(
                initialValue: [
                  'ACTIVE',
                  'ON_HOLD',
                  'COMPLETED',
                  'ARCHIVED',
                ].contains(status)
                    ? status
                    : null,
                decoration: const InputDecoration(labelText: 'Project status'),
                items: ['ACTIVE', 'ON_HOLD', 'COMPLETED', 'ARCHIVED']
                    .map(
                      (v) => DropdownMenuItem(value: v, child: Text(label(v))),
                    )
                    .toList(),
                onChanged: (v) {
                  if (v != null) setState(() => status = v);
                },
              ),
            ],
            const SizedBox(height: 20),
            _ZapActionButton(
              'Save project',
              epoch != s.epoch
                  ? null
                  : () async {
                      if (name.text.trim().isEmpty) {
                        throw const CustomerProblem('Enter a project name.');
                      }
                      if (epoch != s.epoch) return;
                      await s.api.call(
                        existing == null
                            ? '/api/v2/me/projects'
                            : '/api/v2/me/projects/${field(existing, 'id')}',
                        method: existing == null ? 'POST' : 'PATCH',
                        body: {
                          'name': name.text.trim(),
                          'reference': reference.text.trim().isEmpty
                              ? null
                              : reference.text.trim(),
                          if (existing != null) 'status': status,
                        },
                      );
                      if (c.mounted && epoch == s.epoch) Navigator.pop(c);
                    },
            ),
          ],
        ),
      ),
    );
  }
}

class NewSitePage extends StatefulWidget {
  const NewSitePage({
    super.key,
    required this.projects,
    this.site,
    this.initialProjectId,
  });
  final List<Data> projects;
  final Data? site;
  final String? initialProjectId;
  @override
  State<NewSitePage> createState() => _NewSitePageState();
}

class _NewSitePageState extends State<NewSitePage> {
  late final name = TextEditingController(
    text: field(widget.site ?? {}, 'name'),
  );
  late final notes = TextEditingController(
    text: field(widget.site ?? {}, 'accessNotes'),
  );
  late String? address = widget.site?['addressId']?.toString();
  late String? project =
      widget.site?['projectId']?.toString() ?? widget.initialProjectId;
  late bool active = widget.site == null || widget.site!['active'] == true;
  int? _epoch;
  @override
  void dispose() {
    name.dispose();
    notes.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext c) {
    final s = CustomerScope.of(c);
    final epoch = _epoch ??= s.epoch;
    final api = s.api;
    final projects =
        widget.projects.where((p) => p['status'] == 'ACTIVE').toList();
    return RemotePage<List<Data>>(
      title: widget.site == null
          ? 'New construction site'
          : 'Edit construction site',
      load: api.addresses,
      builder: (list, reload) {
        final selectedAddress =
            list.any((a) => a['id'] == address) ? address : null;
        final selectedProject =
            projects.any((p) => p['id'] == project) ? project : null;
        final unavailableProject = project != null && selectedProject == null;
        return ListView(
          padding: const EdgeInsets.all(20),
          physics: const AlwaysScrollableScrollPhysics(),
          children: [
            Text(
              'Set up a delivery location',
              style: Theme.of(c).textTheme.headlineSmall,
            ),
            const SizedBox(height: 8),
            const Text(
              'Choose a saved address and optionally group the site under a project.',
              style: TextStyle(color: muted),
            ),
            const SizedBox(height: 20),
            TextField(
              controller: name,
              maxLength: 200,
              decoration: const InputDecoration(
                label: RequiredLabel('Site name'),
                hintText: 'e.g. Main house or Block A',
              ),
            ),
            const SizedBox(height: 15),
            DropdownButtonFormField<String>(
              key: ValueKey('site-address-$selectedAddress'),
              initialValue: selectedAddress,
              isExpanded: true,
              decoration: const InputDecoration(
                label: RequiredLabel('Delivery address'),
              ),
              items: list
                  .map(
                    (a) => DropdownMenuItem(
                      value: field(a, 'id'),
                      child: Text(
                        field(a, 'label'),
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                  )
                  .toList(),
              onChanged: (v) => setState(() => address = v),
            ),
            if (address != null && selectedAddress == null)
              const Padding(
                padding: EdgeInsets.only(top: 8),
                child: Text(
                  'Choose an available delivery address.',
                  style: TextStyle(color: muted),
                ),
              ),
            TextButton(
              onPressed: () async {
                await Navigator.of(c).push(
                  MaterialPageRoute(builder: (_) => const AddressesPage()),
                );
                if (c.mounted && epoch == s.epoch) await reload();
              },
              child: const Text('Manage delivery addresses'),
            ),
            const SizedBox(height: 10),
            DropdownButtonFormField<String>(
              key: ValueKey(
                'site-project-$selectedProject-$unavailableProject',
              ),
              initialValue: selectedProject ?? (unavailableProject ? null : ''),
              isExpanded: true,
              decoration: const InputDecoration(
                labelText: 'Project (optional)',
              ),
              items: [
                const DropdownMenuItem(value: '', child: Text('No project')),
                ...projects.map(
                  (p) => DropdownMenuItem(
                    value: field(p, 'id'),
                    child: Text(
                      field(p, 'name'),
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                ),
              ],
              onChanged: (v) => setState(() => project = v == '' ? null : v),
            ),
            if (unavailableProject)
              const Padding(
                padding: EdgeInsets.only(top: 8),
                child: Text(
                  'The linked project is not active. Choose an active project or explicitly select No project.',
                  style: TextStyle(color: muted),
                ),
              ),
            const SizedBox(height: 15),
            TextField(
              controller: notes,
              maxLength: 2000,
              maxLines: 3,
              decoration: const InputDecoration(
                labelText: 'Vehicle access / unloading notes (optional)',
              ),
            ),
            if (widget.site != null)
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('Active site'),
                subtitle: const Text(
                  'Allow selection at checkout when eligible.',
                ),
                value: active,
                onChanged: (v) => setState(() => active = v),
              ),
            const SizedBox(height: 20),
            _ZapActionButton(
              'Save site',
              epoch != s.epoch
                  ? null
                  : () async {
                      if (name.text.trim().isEmpty ||
                          selectedAddress == null ||
                          unavailableProject) {
                        throw const CustomerProblem(
                          'Enter a site name, choose an available address and review its project.',
                        );
                      }
                      if (epoch != s.epoch) return;
                      await api.call(
                        widget.site == null
                            ? '/api/v2/me/sites'
                            : '/api/v2/me/sites/${field(widget.site!, 'id')}',
                        method: widget.site == null ? 'POST' : 'PATCH',
                        body: {
                          'name': name.text.trim(),
                          'addressId': selectedAddress,
                          'projectId': project,
                          'accessNotes': notes.text.trim().isEmpty
                              ? null
                              : notes.text.trim(),
                          if (widget.site != null) 'active': active,
                        },
                      );
                      if (c.mounted && epoch == s.epoch) Navigator.pop(c);
                    },
            ),
          ],
        );
      },
    );
  }
}
