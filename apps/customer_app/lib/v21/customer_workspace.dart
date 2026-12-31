import 'dart:async';

import 'package:flutter/material.dart';
import 'package:splyzo_ui/splyzo_ui.dart';

import 'customer_api.dart';
import 'customer_design.dart';
import 'customer_catalog.dart';
import 'customer_reference_auth.dart';
import 'customer_orders.dart';
import 'customer_rfq.dart';
import 'customer_sourcing.dart';
import 'customer_location.dart';
import 'customer_checkout.dart';
export 'customer_rfq.dart';

class ProfilePage extends StatelessWidget {
  const ProfilePage({super.key});
  @override
  Widget build(BuildContext c) {
    final s = CustomerScope.of(c);
    return ListView(
      padding: const EdgeInsets.all(22),
      children: [
        Text(
          SplyzoLanguageScope.of(c).builtAround,
          style: Theme.of(c).textTheme.headlineLarge,
        ),
        const SizedBox(height: 22),
        Panel(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                SplyzoLanguageScope.of(c).chooseLanguage,
                style: const TextStyle(
                  fontSize: 18,
                  fontWeight: FontWeight.w800,
                ),
              ),
              const SizedBox(height: 10),
              Wrap(
                spacing: 8,
                children: [
                  for (final lang in SplyzoLanguage.values)
                    Semantics(
                      button: true,
                      selected: SplyzoLanguageScope.languageOf(c) == lang,
                      label: lang.label,
                      child: ChoiceChip(
                        label: Text(lang.label),
                        selected: SplyzoLanguageScope.languageOf(c) == lang,
                        onSelected: (_) =>
                            SplyzoLanguageScope.onLanguageChangedOf(
                          c,
                        )?.call(lang),
                      ),
                    ),
                ],
              ),
            ],
          ),
        ),
        const SizedBox(height: 15),
        Panel(
          child: Row(
            children: [
              CircleAvatar(
                radius: 28,
                backgroundColor: accent.withValues(alpha: .12),
                child: const Icon(
                  Icons.person_outline,
                  color: accent,
                  size: 30,
                ),
              ),
              const SizedBox(width: 15),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      s.signedIn
                          ? field(
                              s.user!,
                              'displayName',
                              SplyzoLanguageScope.of(c).account,
                            )
                          : SplyzoLanguageScope.of(c).welcomeSplyzo,
                      style: const TextStyle(
                        fontWeight: FontWeight.w800,
                        fontSize: 18,
                      ),
                    ),
                    Text(
                      s.signedIn
                          ? SplyzoLanguageScope.of(c).materialsProjects
                          : SplyzoLanguageScope.of(c).betterWayBuild,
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
          ActionButton(
            SplyzoLanguageScope.of(c).signIn,
            () async => push(c, const SplyzoReferenceAuthScreen()),
          ),
          const SizedBox(height: 8),
          ActionButton(
            SplyzoLanguageScope.of(c).createAccount,
            () async => push(c, const SplyzoReferenceAuthScreen(signUp: true)),
            tonal: true,
          ),
        ],
        Section(SplyzoLanguageScope.of(c).workspace),
        Panel(
          padding: 6,
          child: Column(
            children: [
              _tile(
                c,
                Icons.location_on_outlined,
                SplyzoLanguageScope.of(c).myAddresses,
                const AddressesPage(),
              ),
              _tile(
                c,
                Icons.business_outlined,
                SplyzoLanguageScope.of(c).projectsSites,
                const ProjectsPage(),
              ),
              _tile(
                c,
                Icons.request_quote_outlined,
                SplyzoLanguageScope.of(c).bulkQuotes,
                const RfqsPage(),
              ),
              _tile(
                c,
                Icons.lightbulb_outline,
                SplyzoLanguageScope.of(c).mySuggestions,
                const SuggestionsPage(),
              ),
              _tile(
                c,
                Icons.favorite_border,
                SplyzoLanguageScope.of(c).savedOffers,
                const WishlistPage(),
              ),
              _tile(
                c,
                Icons.notifications_none,
                SplyzoLanguageScope.of(c).notifications,
                const NotificationsPage(),
              ),
            ],
          ),
        ),
        Section(SplyzoLanguageScope.of(c).hereHelp),
        Panel(
          padding: 6,
          child: Column(
            children: [
              _tile(
                c,
                Icons.support_agent,
                SplyzoLanguageScope.of(c).helpSupport,
                const SupportPage(),
              ),
              _tile(
                c,
                Icons.policy_outlined,
                SplyzoLanguageScope.of(c).returnPolicy,
                ContentPage(
                  'return-refund-policy',
                  SplyzoLanguageScope.of(c).returnPolicy,
                ),
              ),
              _tile(
                c,
                Icons.privacy_tip_outlined,
                SplyzoLanguageScope.of(c).privacyPolicy,
                ContentPage(
                  'privacy-policy',
                  SplyzoLanguageScope.of(c).privacyPolicy3,
                ),
              ),
            ],
          ),
        ),
        if (s.signedIn) ...[
          const SizedBox(height: 22),
          ActionButton(SplyzoLanguageScope.of(c).signOut, () async {
            if (await confirm(
              c,
              c.splyzo.signOut70d4,
              SplyzoLanguageScope.of(c).savedOrdersSitesRemainSecurely,
            )) {
              await s.signOut();
            }
          }, tonal: true),
        ],
        const SizedBox(height: 25),
        Text(
          SplyzoLanguageScope.of(c).splyzoMATERIALSWHATSNEXT,
          textAlign: TextAlign.center,
          style: const TextStyle(color: muted, fontSize: 9, letterSpacing: 1),
        ),
      ],
    );
  }

  Widget _tile(BuildContext c, IconData icon, String text, Widget page) =>
      ListTile(
        leading: Icon(icon, color: ink),
        title: Text(
          text,
          style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
        ),
        trailing: const Icon(Icons.chevron_right, size: 19),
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
      appBar: AppBar(
        title: Text(SplyzoLanguageScope.of(c).deliveryAddresses),
      ),
      body: SignedIn(
        child: RemotePage<List<Data>>(
          load: s.api.addresses,
          builder: (list, reload) => ListView(
            padding: const EdgeInsets.all(22),
            children: [
              Text(
                SplyzoLanguageScope.of(c).deliverRightPlace,
                style:
                    const TextStyle(fontSize: 24, fontWeight: FontWeight.w800),
              ),
              const SizedBox(height: 20),
              if (list.isEmpty)
                EmptyState(
                  SplyzoLanguageScope.of(c).whereBuilding,
                  SplyzoLanguageScope.of(c)
                      .saveAddressCheckSupplierCoverageDelivery,
                ),
              ...list.map(
                (a) => Padding(
                  padding: const EdgeInsets.only(bottom: 12),
                  child: Panel(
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
                                  fontSize: 18,
                                ),
                              ),
                            ),
                            if (a['isDefault'] == true)
                              const StatusPill('DEFAULT'),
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
                            ActionButton(
                              s.address?['id'] == a['id']
                                  ? SplyzoLanguageScope.of(c).selected
                                  : SplyzoLanguageScope.of(c).deliverHere,
                              () async {
                                s.chooseAddress(a);
                                notice(c, c.splyzo.deliverySiteSelected);
                                if (returnOnSelection && c.mounted) {
                                  Navigator.pop(c);
                                }
                              },
                            ),
                            ActionButton(
                              SplyzoLanguageScope.of(c).edit,
                              () async {
                                await Navigator.push(
                                  c,
                                  MaterialPageRoute(
                                    builder: (_) => AddressEditor(address: a),
                                  ),
                                );
                                reload();
                              },
                              tonal: true,
                            ),
                            IconButton(
                              tooltip: SplyzoLanguageScope.of(
                                c,
                              ).deleteAddress,
                              onPressed: () async {
                                if (!await confirm(
                                  c,
                                  SplyzoLanguageScope.of(c)
                                      .deleteThisAddressQuestion,
                                  SplyzoLanguageScope.of(c)
                                      .existingOrdersRetainDeliveryDetails,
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
                                          ? e.localizedMessage(c.splyzo)
                                          : c.splyzo.unableToDeleteAddress,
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
              ActionButton(
                SplyzoLanguageScope.of(c).addDeliveryAddress2,
                () async {
                  await Navigator.push(
                    c,
                    MaterialPageRoute(builder: (_) => const AddressEditor()),
                  );
                  reload();
                },
                icon: Icons.add,
              ),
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
  const AddressEditor({
    super.key,
    this.address,
    this.initialLocation,
    this.locationLookup = lookupCurrentDeliveryLocation,
  });
  final Data? address, initialLocation;
  final LocationLookup locationLookup;
  @override
  State<AddressEditor> createState() => _AddressEditorState();
}

class _AddressEditorState extends State<AddressEditor> {
  final form = GlobalKey<FormState>();
  final controls = <String, TextEditingController>{};
  String? city;
  bool defaultAddress = false;
  bool removeGps = false;
  bool gpsConsent = false;
  Data? recapturedGps;
  String? recaptureSnapshot;
  bool recapturing = false;

  String get _locationSnapshot => [
        city ?? '',
        controls['line1']?.text.trim() ?? '',
        controls['line2']?.text.trim() ?? '',
        controls['locality']?.text.trim() ?? '',
        controls['postalCode']?.text.trim() ?? '',
      ].join('|');

  bool get _hasGps =>
      recapturedGps != null ||
      widget.address?['gpsConsent'] == true ||
      (widget.initialLocation?['gpsConsent'] == true &&
          widget.initialLocation?['latitude'] != null);

  bool get _gpsWillDrop =>
      widget.address?['gpsConsent'] == true &&
      (removeGps || _gpsStale || !gpsConsent) &&
      recapturedGps == null;

  /// True when location fields no longer match the address the saved GPS
  /// was captured for; the coordinates are then stale and must be cleared.
  bool get _gpsStale {
    final original = widget.address;
    if (original == null || original['gpsConsent'] != true) return false;
    bool differs(String key, String current) =>
        field(original, key).trim() != current.trim();
    return city != original['cityId']?.toString() ||
        differs('line1', controls['line1']?.text ?? '') ||
        differs('line2', controls['line2']?.text ?? '') ||
        differs('locality', controls['locality']?.text ?? '') ||
        differs('postalCode', controls['postalCode']?.text ?? '');
  }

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
    gpsConsent = widget.address?['gpsConsent'] == true ||
        widget.initialLocation?['gpsConsent'] == true;
  }

  Future<void> _recapture() async {
    if (recapturing) return;
    setState(() => recapturing = true);
    final strings = SplyzoLanguageScope.of(context);
    try {
      final found = await widget.locationLookup();
      final accuracy = double.tryParse(field(found, 'gpsAccuracyM'));
      if (accuracy == null || accuracy > 500) {
        throw CustomerProblem(strings.gpsWeak);
      }
      if (!mounted) return;
      setState(() {
        recapturedGps = found;
        removeGps = false;
        gpsConsent = true;
        recaptureSnapshot = _locationSnapshot;
      });
    } catch (e) {
      if (mounted) {
        notice(
          context,
          e is CustomerProblem
              ? e.localizedMessage(context.splyzo)
              : context.splyzo.couldNotFindYourLocation,
        );
      }
    } finally {
      if (mounted) setState(() => recapturing = false);
    }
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
      title: widget.address == null
          ? SplyzoLanguageScope.of(context).newDeliveryAddress
          : SplyzoLanguageScope.of(context).editAddress,
      load: () =>
          s.api.allPages('/api/v2/delivery/cities', authenticated: false),
      builder: (cities, reload) => Form(
        key: form,
        autovalidateMode: AutovalidateMode.onUserInteraction,
        child: SingleChildScrollView(
          keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
          padding: const EdgeInsets.all(22),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                SplyzoLanguageScope.of(context).whereShouldDeliver,
                style:
                    const TextStyle(fontSize: 25, fontWeight: FontWeight.w800),
              ),
              const SizedBox(height: 8),
              Text(
                SplyzoLanguageScope.of(context).addSiteAddressContactDelivery,
                style: const TextStyle(color: muted),
              ),
              const SizedBox(height: 20),
              DropdownButtonFormField<String>(
                initialValue: cities.any((e) => e['id'] == city) ? city : null,
                isExpanded: true,
                decoration: InputDecoration(
                  label: RequiredLabel(SplyzoLanguageScope.of(c).deliveryCity),
                ),
                items: cities
                    .map(
                      (a) => DropdownMenuItem(
                        value: field(a, 'id'),
                        child: Text(field(a, 'name')),
                      ),
                    )
                    .toList(),
                onChanged: (v) => setState(() => city = v),
                validator: (v) => v == null
                    ? SplyzoLanguageScope.of(c).chooseActiveDeliveryCity
                    : null,
              ),
              if (cities.isEmpty)
                Padding(
                  padding: const EdgeInsets.all(12),
                  child: Text(
                    SplyzoLanguageScope.of(
                      context,
                    ).deliveryAvailableCityYetPleaseContact,
                  ),
                ),
              const SizedBox(height: 14),
              ...controls.entries.map(
                (e) => Padding(
                  padding: const EdgeInsets.only(bottom: 14),
                  child: TextFormField(
                    controller: e.value,
                    onChanged: (_) => setState(() {}),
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
                          ? Text(
                              SplyzoLanguageScope.of(context).landmarkOptional,
                            )
                          : RequiredLabel(
                              {
                                'label': SplyzoLanguageScope.of(
                                  context,
                                ).addressLabel,
                                'recipientName':
                                    SplyzoLanguageScope.of(c).recipientName,
                                'phoneE164':
                                    SplyzoLanguageScope.of(c).mobileNumber4,
                                'line1': SplyzoLanguageScope.of(c)
                                    .buildingPlotStreet,
                                'locality':
                                    SplyzoLanguageScope.of(c).areaLocality,
                                'postalCode': SplyzoLanguageScope.of(c).pinCode,
                              }[e.key]!,
                            ),
                      prefixText: e.key == 'phoneE164' ? '+91  ' : null,
                      floatingLabelBehavior: FloatingLabelBehavior.always,
                      hintText: {
                        'label': SplyzoLanguageScope.of(context).eGNewHome,
                        'phoneE164': SplyzoLanguageScope.of(c).digitNumber10,
                        'postalCode': SplyzoLanguageScope.of(c).digitPinCode6,
                      }[e.key],
                    ),
                    validator: (value) {
                      final v = value?.trim() ?? '';
                      if (e.key == 'line2') return null;
                      if (v.isEmpty) {
                        return SplyzoLanguageScope.of(c).fieldRequired;
                      }
                      if (e.key == 'postalCode' &&
                          !RegExp(r'^[1-9]\d{5}$').hasMatch(v)) {
                        return SplyzoLanguageScope.of(c).enter6DigitPinCode;
                      }
                      if (e.key == 'phoneE164' &&
                          !RegExp(
                            r'^[6-9]\d{9}$',
                          ).hasMatch(indianMobileDigits(v))) {
                        return SplyzoLanguageScope.of(c)
                            .enterValid10DigitMobileNumber;
                      }
                      return null;
                    },
                  ),
                ),
              ),
              if (_hasGps) ...[
                SwitchListTile(
                  key: const Key('address-gps-consent'),
                  contentPadding: EdgeInsets.zero,
                  title: Text(SplyzoLanguageScope.of(c).gpsConsentSwitch),
                  subtitle: Text(SplyzoLanguageScope.of(c).gpsSaved),
                  value: gpsConsent && !removeGps,
                  onChanged: (v) => setState(() {
                    gpsConsent = v;
                    removeGps = !v;
                  }),
                ),
                if (_gpsWillDrop)
                  Row(
                    children: [
                      const Icon(
                        Icons.location_off_outlined,
                        color: muted,
                        size: 20,
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          '${SplyzoLanguageScope.of(c).gpsDropWarning} ${SplyzoLanguageScope.of(c).gpsRemovedAddressChanged}',
                        ),
                      ),
                      if (removeGps && !_gpsStale)
                        TextButton(
                          onPressed: () => setState(() {
                            removeGps = false;
                            gpsConsent = true;
                          }),
                          child: Text(SplyzoLanguageScope.of(c).keepGps),
                        ),
                    ],
                  ),
                const SizedBox(height: 8),
              ],
              if (widget.address != null) ...[
                Align(
                  alignment: Alignment.centerLeft,
                  child: TextButton.icon(
                    key: const Key('address-gps-recapture'),
                    onPressed: recapturing ? null : _recapture,
                    icon: const Icon(Icons.my_location_rounded),
                    label: Text(
                      recapturing
                          ? SplyzoLanguageScope.of(c).loading
                          : SplyzoLanguageScope.of(c).gpsRecapture,
                    ),
                  ),
                ),
                const SizedBox(height: 8),
              ],
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: Text(
                  SplyzoLanguageScope.of(context).defaultDeliveryAddress,
                ),
                value: defaultAddress,
                onChanged: (v) => setState(() => defaultAddress = v),
              ),
              const SizedBox(height: 14),
              ActionButton(
                SplyzoLanguageScope.of(context).saveAddress,
                () async {
                  if (!form.currentState!.validate()) return;
                  final recaptureStale = recapturedGps != null &&
                      recaptureSnapshot != _locationSnapshot;
                  final body = <String, dynamic>{
                    'cityId': city,
                    'isDefault': defaultAddress,
                    for (final e in controls.entries)
                      if (e.key != 'phoneE164' &&
                          e.key != 'line2' &&
                          e.value.text.trim().isNotEmpty)
                        e.key: e.value.text.trim(),
                    // Explicit null clears a saved landmark.
                    'line2': controls['line2']!.text.trim().isEmpty
                        ? null
                        : controls['line2']!.text.trim(),
                    'phoneE164':
                        '+91${indianMobileDigits(controls['phoneE164']!.text)}',
                    if (recapturedGps != null &&
                        gpsConsent &&
                        !recaptureStale) ...{
                      'latitude': recapturedGps!['latitude'],
                      'longitude': recapturedGps!['longitude'],
                      'gpsConsent': true,
                      'gpsAccuracyM': recapturedGps!['gpsAccuracyM'],
                      'gpsCapturedAt': recapturedGps!['gpsCapturedAt'],
                    } else if (removeGps ||
                        _gpsStale ||
                        !gpsConsent ||
                        recaptureStale) ...{
                      // Explicit clear: stale/unconsented coordinates must
                      // not follow an edited address.
                      if (widget.address?['gpsConsent'] == true ||
                          recapturedGps != null) ...{
                        'latitude': null,
                        'longitude': null,
                      },
                    } else if (widget.initialLocation?['latitude'] != null &&
                        widget.initialLocation?['gpsConsent'] == true &&
                        city == widget.initialLocation?['cityId']?.toString() &&
                        controls['postalCode']!.text.trim() ==
                            field(widget.initialLocation!, 'postalCode') &&
                        controls['locality']!.text.trim() ==
                            field(widget.initialLocation!, 'locality')) ...{
                      'latitude': widget.initialLocation!['latitude'],
                      'longitude': widget.initialLocation!['longitude'],
                      'gpsConsent': true,
                      'gpsAccuracyM': widget.initialLocation!['gpsAccuracyM'],
                      'gpsCapturedAt': widget.initialLocation!['gpsCapturedAt'],
                    },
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
                    throw const CustomerProblem.of(
                      CustomerProblemKind.couldNotConfirmSavedAddress,
                    );
                  }
                  s.chooseAddress(result);
                  Navigator.pop(c);
                },
              ),
              const SizedBox(height: 20),
            ],
          ),
        ),
      ),
    );
  }
}

class WishlistPage extends StatefulWidget {
  const WishlistPage({super.key});
  @override
  State<WishlistPage> createState() => _WishlistPageState();
}

class _WishlistPageState extends State<WishlistPage> {
  int _generation = 0;
  @override
  Widget build(BuildContext c) {
    final s = CustomerScope.of(c);
    return Scaffold(
      appBar: AppBar(
        title: Text(SplyzoLanguageScope.of(context).savedOffers),
      ),
      body: SignedIn(
        child: CustomerPagedList(
          key: ValueKey(_generation),
          loadPage: (cursor) =>
              s.api.pageOf('/api/v2/me/wishlist', cursor: cursor),
          empty: EmptyState(
            SplyzoLanguageScope.of(context).saveLittleInspiration,
            SplyzoLanguageScope.of(c).tapHeartSupplierOfferFindHere,
          ),
          itemBuilder: (p) => Padding(
            padding: const EdgeInsets.only(bottom: 14),
            child: Panel(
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
                  Text(
                    '${price(p['unitPrice'], SplyzoLanguageScope.of(context))} / ${p['unitCode']}',
                  ),
                  const SizedBox(height: 14),
                  ActionButton(
                    p['available'] == true
                        ? SplyzoLanguageScope.of(
                            context,
                          ).reviewLatestSupplierOffers
                        : SplyzoLanguageScope.of(context).checkAvailability,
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
                        if (mounted) setState(() => _generation++);
                      } catch (e) {
                        if (c.mounted) {
                          notice(c, c.splyzo.unableToRemoveSavedOffer);
                        }
                      }
                    },
                    child: Text(
                      SplyzoLanguageScope.of(context).removeSavedOffer,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Bell with unread badge. Polls while the app is open (in-app only, no
/// push claim); signed-out users see a plain bell.
class NotificationBellButton extends StatefulWidget {
  const NotificationBellButton({
    super.key,
    required this.onPressed,
    this.color,
  });
  final VoidCallback onPressed;
  final Color? color;
  @override
  State<NotificationBellButton> createState() => _NotificationBellButtonState();
}

class _NotificationBellButtonState extends State<NotificationBellButton>
    with WidgetsBindingObserver {
  int unread = 0;
  Timer? _timer;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    WidgetsBinding.instance.addPostFrameCallback((_) => _poll());
    _timer = Timer.periodic(const Duration(seconds: 45), (_) => _poll());
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) _poll();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _timer?.cancel();
    super.dispose();
  }

  Future<void> _poll() async {
    if (_busy || !mounted) return;
    final lifecycle = WidgetsBinding.instance.lifecycleState;
    if (lifecycle != null && lifecycle != AppLifecycleState.resumed) {
      return;
    }
    final scope = CustomerScope.of(context);
    if (!scope.signedIn) {
      if (unread != 0 && mounted) setState(() => unread = 0);
      return;
    }
    _busy = true;
    try {
      final page = object(
        await scope.api.call('/api/v2/me/notifications', query: {'limit': '1'}),
      );
      final count = page['unreadCount'];
      if (mounted && count is int && count >= 0) {
        setState(() => unread = count);
      }
    } catch (_) {
      // Keep last count; next poll retries.
    } finally {
      _busy = false;
    }
  }

  @override
  Widget build(BuildContext context) {
    final strings = SplyzoLanguageScope.of(context);
    final label = unread > 0
        ? '${strings.notifications}: $unread'
        : strings.notifications;
    return Semantics(
      button: true,
      label: label,
      child: IconButton(
        key: const Key('customer-notification-bell'),
        tooltip: label,
        onPressed: widget.onPressed,
        icon: Badge(
          isLabelVisible: unread > 0,
          label: Text(unread > 99 ? '99+' : '$unread'),
          child: Icon(
            Icons.notifications_none_rounded,
            color: widget.color,
            size: 26,
          ),
        ),
      ),
    );
  }
}

final _uuidPattern = RegExp(
  r'^[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}$',
);

/// Exact single-segment id for [prefix], or null. Rejects extra segments,
/// query/fragment, traversal and non-UUID ids so a crafted deepLink can
/// never steer the app to an arbitrary record.
String? _deepLinkId(String deepLink, String prefix) {
  if (!deepLink.startsWith(prefix)) return null;
  final id = deepLink.substring(prefix.length);
  return _uuidPattern.hasMatch(id) ? id : null;
}

/// Checkout entry from a notice: fetch fresh cart + quote, verify the
/// quote identity, then continue checkout with that quote. A placed
/// quote goes to its order instead.
class CheckoutEntryPage extends StatelessWidget {
  const CheckoutEntryPage(this.quoteId, {super.key});
  final String quoteId;
  @override
  Widget build(BuildContext context) {
    final s = CustomerScope.of(context);
    return RemotePage<Data>(
      title: SplyzoLanguageScope.of(context).continueCheckout,
      load: () async {
        final results = await Future.wait([
          s.api.cart(),
          s.api.checkoutQuote(quoteId),
        ]);
        final cart = results[0], quote = results[1];
        if (field(quote, 'id') != quoteId) {
          throw const CustomerProblem.of(
            CustomerProblemKind.couldNotVerifyThisCheckoutPleaseCheck,
          );
        }
        cartVersion(cart); // throws a handled error on a corrupt cart
        return {'cart': cart, 'quote': quote};
      },
      builder: (data, reload) {
        final cart = object(data['cart']);
        final quote = object(data['quote']);
        final placed = field(quote, 'placedOrderId');
        if (_uuidPattern.hasMatch(placed)) return OrderPage(placed);
        final open = validateQuote(quote, expectedId: quoteId);
        return CheckoutPage(
          cartVersion: cartVersion(cart),
          initialQuote: open ? quote : null,
          initialAddressId: field(quote, 'addressId').isEmpty
              ? null
              : field(quote, 'addressId'),
          embedded: true,
        );
      },
    );
  }
}

/// Known customer deepLinks only; unknown links open nothing. When the
/// payload also carries an id it must match the deepLink id. The button
/// label names the actual target.
({Widget page, String label})? customerDeepLinkTarget(
  String deepLink,
  Data payload,
  SplyzoStrings strings,
) {
  final orderId = field(payload, 'orderId');
  final linkedOrder = _deepLinkId(deepLink, '/orders/');
  if (linkedOrder != null) {
    if (orderId.isNotEmpty && orderId != linkedOrder) return null;
    return (page: OrderPage(linkedOrder), label: strings.viewOrder);
  }
  final linkedSupport = _deepLinkId(deepLink, '/support/cases/');
  if (linkedSupport != null) {
    final caseId = field(payload, 'caseId');
    if (caseId.isNotEmpty && caseId != linkedSupport) return null;
    return (page: ConversationPage(linkedSupport), label: strings.viewSupport);
  }
  final linkedCheckout = _deepLinkId(deepLink, '/checkouts/');
  if (linkedCheckout != null) {
    // The payload quote must be the linked quote — never continue a
    // different checkout than the notice was about.
    if (field(payload, 'quoteId') != linkedCheckout) return null;
    return (
      page: CheckoutEntryPage(linkedCheckout),
      label: strings.continueCheckout,
    );
  }
  if (deepLink.isEmpty && _uuidPattern.hasMatch(orderId)) {
    return (page: OrderPage(orderId), label: strings.viewOrder);
  }
  final linkedSuggestion = _deepLinkId(deepLink, '/product-suggestions/');
  if (linkedSuggestion != null) {
    final suggestionId = field(payload, 'sourcingRequestId');
    if (suggestionId.isNotEmpty && suggestionId != linkedSuggestion) {
      return null;
    }
    return (
      page: SuggestionDetailPage(linkedSuggestion),
      label: strings.viewSuggestion,
    );
  }
  return null;
}

Widget? customerDeepLinkPage(String deepLink, Data payload) =>
    customerDeepLinkTarget(
      deepLink,
      payload,
      const SplyzoStrings(SplyzoLanguage.english),
    )?.page;

/// Simple localised title/body for known customer events (same pattern as
/// supplier notifications); unknown events keep the server text as-is
/// for English and a generic localised text otherwise.
({String title, String body}) customerNotificationText(
  Data notice,
  SplyzoStrings strings,
) {
  final payload = object(notice['payload']);
  var event = field(payload, 'eventType');
  // Sourcing notices: eventType may be the bare status or SOURCING_<status>;
  // older payloads carry only status.
  if (event.startsWith('SOURCING_')) event = event.substring(9);
  const sourcingStatuses = {
    'NEW',
    'UNDER_REVIEW',
    'SOURCED',
    'DECLINED',
    'DUPLICATE',
  };
  if (!sourcingStatuses.contains(event) &&
      field(notice, 'deepLink').startsWith('/product-suggestions/')) {
    final status = field(payload, 'status');
    if (sourcingStatuses.contains(status)) event = status;
  }
  return switch (event) {
    'ORDER_AWAITING_PAYMENT' => (
        title: strings.payPendingTitle,
        body: strings.payPendingBody,
      ),
    'ORDER_CANCELLED' => (
        title: strings.orderCancelledTitle,
        body: strings.orderCancelledBody,
      ),
    'ORDER_RESERVATION_EXPIRED' => (
        title: strings.orderExpiredTitle,
        body: strings.orderExpiredBody,
      ),
    'PAYMENT_CAPTURED_ORDER_CONFIRMED' => (
        title: strings.paymentDoneTitle,
        body: strings.paymentDoneBody,
      ),
    'ORDER_COD_SELECTED' => (
        title: strings.cashOnDelivery,
        body: strings.codSelectedBody,
      ),
    'SUPPLIER_ORDER_ACCEPTED' => (
        title: strings.supplierAcceptedTitle,
        body: strings.supplierAcceptedBody,
      ),
    'SUPPLIER_ORDER_REJECTED' => (
        title: strings.supplierRejectedTitle,
        body: strings.supplierRejectedBody,
      ),
    'CHECKOUT_DELIVERY_CONFIRMED' => (
        title: strings.deliveryConfirmedTitle,
        body: strings.deliveryConfirmedBody,
      ),
    'CHECKOUT_DELIVERY_REVOKED' => (
        title: strings.deliveryCancelledTitle,
        body: strings.deliveryCancelledBody,
      ),
    'SUPPLIER_ORDER_CANCELLED' => (
        title: strings.supplierOrderCancelledTitle,
        body: strings.supplierOrderCancelledBody,
      ),
    // Support (6 customer events).
    'ADMIN_SUPPORT_MESSAGE' => (
        title: strings.supportReplyTitle,
        body: strings.supportReplyBody,
      ),
    'ADMIN_SUPPORT_ASSIGNED' => (
        title: strings.supportAssignedTitle,
        body: strings.supportAssignedBody,
      ),
    'ADMIN_SUPPORT_IN_PROGRESS' => (
        title: strings.supportWorkingTitle,
        body: strings.supportWorkingBody,
      ),
    'ADMIN_SUPPORT_WAITING_CUSTOMER' => (
        title: strings.supportWaitingTitle,
        body: strings.supportWaitingBody,
      ),
    'ADMIN_SUPPORT_RESOLVED' => (
        title: strings.supportResolvedTitle,
        body: strings.supportResolvedBody,
      ),
    'ADMIN_SUPPORT_CLOSED' => (
        title: strings.supportClosedTitle,
        body: strings.supportClosedBody,
      ),
    // Refunds (4 customer events).
    'REFUND_INDEPENDENTLY_APPROVED' => (
        title: strings.refundApprovedTitle,
        body: strings.refundApprovedBody,
      ),
    'RAZORPAY_REFUND_PROCESSED_CONFIRMED' => (
        title: strings.refundProcessedTitle,
        body: strings.refundProcessedBody,
      ),
    'RAZORPAY_REFUND_PENDING' => (
        title: strings.refundPendingTitle,
        body: strings.refundPendingBody,
      ),
    'RAZORPAY_REFUND_MANUAL_REVIEW' => (
        title: strings.refundReviewTitle,
        body: strings.refundReviewBody,
      ),
    // Sourcing / product suggestions.
    'NEW' => (title: strings.sourcingNewTitle, body: strings.sourcingNewBody),
    'UNDER_REVIEW' => (
        title: strings.sourcingReviewTitle,
        body: strings.sourcingReviewBody,
      ),
    'SOURCED' => (
        title: strings.sourcingSourcedTitle,
        body: strings.sourcingSourcedBody,
      ),
    'DECLINED' => (
        title: strings.sourcingDeclinedTitle,
        body: strings.sourcingDeclinedBody,
      ),
    'DUPLICATE' => (
        title: strings.sourcingDuplicateTitle,
        body: strings.sourcingDuplicateBody,
      ),
    _ => strings.language == SplyzoLanguage.english
        ? (title: field(notice, 'title'), body: field(notice, 'body'))
        : (title: strings.notifications, body: strings.updatesHere),
  };
}

class NotificationsPage extends StatefulWidget {
  const NotificationsPage({super.key});
  @override
  State<NotificationsPage> createState() => _NotificationsPageState();
}

class _NotificationsPageState extends State<NotificationsPage> {
  String? cursor;
  final items = <Data>[];
  final _seenCursors = <String>{};
  int _generation = 0;
  int? _epoch;
  @override
  Widget build(BuildContext c) {
    final s = CustomerScope.of(c);
    // Account changed: another user's inbox must never linger.
    if (_epoch != s.epoch) {
      _epoch = s.epoch;
      _generation++;
      cursor = null;
      items.clear();
      _seenCursors.clear();
    }
    return Scaffold(
      appBar: AppBar(title: Text(SplyzoLanguageScope.of(c).notifications)),
      body: SignedIn(
        child: RemotePage<CustomerPage>(
          key: ValueKey(s.epoch),
          beforeRefresh: () {
            // Invalidate any in-flight page load so a slow earlier
            // response cannot append stale items after the refresh.
            _generation++;
            cursor = null;
            items.clear();
            _seenCursors.clear();
          },
          load: () async {
            final generation = ++_generation;
            final requestedCursor = cursor;
            final p = page(
              await s.api.call(
                '/api/v2/me/notifications',
                query: {if (requestedCursor != null) 'cursor': requestedCursor},
              ),
            );
            if (generation != _generation || _epoch != s.epoch) return p;
            if (requestedCursor == null) {
              items.clear();
              _seenCursors.clear();
            } else {
              _seenCursors.add(requestedCursor);
            }
            for (final i in p.items) {
              if (!items.any((x) => x['id'] == i['id'])) items.add(i);
            }
            return p;
          },
          builder: (p, reload) => ListView(
            padding: const EdgeInsets.all(22),
            children: [
              if (items.isEmpty && !p.capped)
                EmptyState(
                  SplyzoLanguageScope.of(c).noUpdatesYet,
                  SplyzoLanguageScope.of(c).updatesHere,
                  icon: Icons.notifications_none_rounded,
                ),
              ...items.map((n) {
                final text = customerNotificationText(
                  n,
                  SplyzoLanguageScope.of(c),
                );
                return Padding(
                  padding: const EdgeInsets.only(bottom: 12),
                  child: Panel(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          text.title,
                          style: const TextStyle(fontWeight: FontWeight.w800),
                        ),
                        const SizedBox(height: 8),
                        Text(
                          text.body,
                          style: const TextStyle(color: muted, fontSize: 12),
                        ),
                        const SizedBox(height: 12),
                        ActionButton(
                          n['readAt'] == null
                              ? SplyzoLanguageScope.of(c).markRead
                              : SplyzoLanguageScope.of(c).readDone,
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
                        Builder(
                          builder: (context) {
                            final target = customerDeepLinkTarget(
                              field(n, 'deepLink'),
                              object(n['payload']),
                              SplyzoLanguageScope.of(context),
                            );
                            if (target == null) return const SizedBox.shrink();
                            final page = target.page;
                            return Semantics(
                              button: true,
                              label:
                                  '${SplyzoLanguageScope.of(context).openUpdate}: ${target.label}',
                              child: TextButton.icon(
                                onPressed: () async {
                                  if (n['readAt'] == null) {
                                    try {
                                      await s.api.call(
                                        '/api/v2/me/notifications/${n['id']}/read',
                                        method: 'POST',
                                        body: {},
                                      );
                                    } catch (_) {}
                                  }
                                  if (context.mounted) push(context, page);
                                },
                                icon: const Icon(Icons.arrow_forward_rounded),
                                label: Text(target.label),
                              ),
                            );
                          },
                        ),
                      ],
                    ),
                  ),
                );
              }),
              MoreItemsDisclosure(
                show: p.capped ||
                    (p.nextCursor != null &&
                        (p.nextCursor == cursor ||
                            _seenCursors.contains(p.nextCursor))),
              ),
              if (p.nextCursor != null &&
                  p.nextCursor != cursor &&
                  !_seenCursors.contains(p.nextCursor))
                OutlinedButton(
                  onPressed: () {
                    cursor = p.nextCursor;
                    reload();
                  },
                  child: Text(SplyzoLanguageScope.of(c).loadEarlierUpdates),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Call/WhatsApp support from admin settings. Hidden when admin has not
/// added a number — never a hard-coded/demo number.
class SupportContactActions extends StatefulWidget {
  const SupportContactActions({super.key, this.orderReference});
  final String? orderReference;
  @override
  State<SupportContactActions> createState() => _SupportContactActionsState();
}

class _SupportContactActionsState extends State<SupportContactActions> {
  Future<Data>? _future;
  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _future ??= () async {
      try {
        return object(
          await CustomerScope.of(
            context,
          ).api.call('/api/v2/support/contact', authenticated: false),
        );
      } catch (_) {
        return <String, dynamic>{};
      }
    }();
  }

  @override
  Widget build(BuildContext context) {
    final strings = SplyzoLanguageScope.of(context);
    return FutureBuilder<Data>(
      future: _future,
      builder: (context, snapshot) {
        final data = snapshot.data ?? <String, dynamic>{};
        final phone = field(data, 'supportPhone');
        final whatsapp = field(data, 'supportWhatsapp');
        if (phone.isEmpty && whatsapp.isEmpty) {
          return snapshot.connectionState == ConnectionState.done
              ? Text(
                  strings.supportUnavailable,
                  style: const TextStyle(color: muted, fontSize: 12),
                )
              : const SizedBox.shrink();
        }
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              strings.helpSupport,
              style: const TextStyle(fontWeight: FontWeight.w800),
            ),
            const SizedBox(height: 8),
            SplyzoContactActions(
              phone: phone.isEmpty ? null : phone,
              whatsapp: whatsapp.isEmpty ? null : whatsapp,
              whatsappMessage: widget.orderReference == null
                  ? null
                  : SplyzoLanguageScope.of(context)
                      .orderLine4(widget.orderReference),
            ),
          ],
        );
      },
    );
  }
}

class SupportPage extends StatefulWidget {
  const SupportPage({super.key, this.orderId});
  final String? orderId;
  @override
  State<SupportPage> createState() => _SupportPageState();
}

class _SupportPageState extends State<SupportPage> {
  int _generation = 0;
  @override
  Widget build(BuildContext c) {
    final s = CustomerScope.of(c);
    final orderId = widget.orderId;
    return Scaffold(
      appBar: AppBar(title: Text(SplyzoLanguageScope.of(c).helpSupport)),
      body: SignedIn(
        child: CustomerPagedList(
          key: ValueKey('${s.epoch}|$orderId|$_generation'),
          loadPage: (cursor) =>
              s.api.supportCasesPage(cursor: cursor, orderId: orderId),
          header: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                SplyzoLanguageScope.of(context).letSSortOut,
                style: Theme.of(c).textTheme.headlineLarge,
              ),
              const SizedBox(height: 12),
              Text(
                SplyzoLanguageScope.of(context).sendMessageSupportTeamKeepEvery,
                style: const TextStyle(color: muted),
              ),
              const SizedBox(height: 18),
              const SupportContactActions(),
              const SizedBox(height: 22),
              ActionButton(
                SplyzoLanguageScope.of(context).createSupportRequest,
                () async {
                  await Navigator.push(
                    c,
                    MaterialPageRoute(
                      builder: (_) => NewSupportPage(orderId: orderId),
                    ),
                  );
                  if (mounted) setState(() => _generation++);
                },
                icon: Icons.add,
              ),
              Section(SplyzoLanguageScope.of(context).conversations),
            ],
          ),
          empty: EmptyState(
            SplyzoLanguageScope.of(context).supportRequests,
            SplyzoLanguageScope.of(c).weReHereWheneverNeedHand,
          ),
          itemBuilder: (p) => Padding(
            padding: const EdgeInsets.only(bottom: 12),
            child: Panel(
              padding: 5,
              child: ListTile(
                title: Text(field(p, 'subject')),
                subtitle: Text(
                  '${p['publicNumber']} · ${SplyzoLanguageScope.of(c).statusLabel(field(p, 'status'))}',
                ),
                trailing: const Icon(Icons.chevron_right),
                onTap: () => push(c, ConversationPage(field(p, 'id'))),
              ),
            ),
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
      appBar: AppBar(
        title: Text(SplyzoLanguageScope.of(context).newSupportRequest),
      ),
      body: ListView(
        padding: const EdgeInsets.all(22),
        children: [
          TextField(
            controller: subject,
            maxLength: 250,
            decoration: InputDecoration(
              label:
                  RequiredLabel(SplyzoLanguageScope.of(c).subject8Characters),
            ),
          ),
          const SizedBox(height: 16),
          TextField(
            controller: message,
            maxLines: 6,
            maxLength: 3000,
            decoration: InputDecoration(
              label: RequiredLabel(SplyzoLanguageScope.of(c).tellUsHowWeHelp8),
            ),
          ),
          const SizedBox(height: 20),
          ActionButton(SplyzoLanguageScope.of(context).sendRequest, () async {
            if (subject.text.trim().length < 8 ||
                message.text.trim().length < 8) {
              throw const CustomerProblem.of(
                CustomerProblemKind.pleaseAddSubjectAndMessageOfAt,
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
      title: SplyzoLanguageScope.of(context).supportConversation,
      load: () async =>
          object(await s.api.call('/api/v2/support/cases/${widget.id}')),
      builder: (p, reload) => ListView(
        padding: const EdgeInsets.all(22),
        children: [
          Text(field(p, 'subject'), style: Theme.of(c).textTheme.headlineSmall),
          const SizedBox(height: 10),
          Align(
            alignment: Alignment.centerLeft,
            child: StatusPill(field(p, 'status')),
          ),
          const SizedBox(height: 20),
          if ((loadedEarlier ? earlierCursor : p['previousCursor']) != null)
            ActionButton(
              loadingEarlier
                  ? SplyzoLanguageScope.of(context).loadingEarlierMessages
                  : SplyzoLanguageScope.of(context).loadEarlierMessages,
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
                            '/api/v2/support/cases/${widget.id}',
                            query: {'before': cursor},
                          ),
                        );
                        if (!mounted || s.epoch != epoch) return;
                        if (field(page, 'id') != widget.id) {
                          throw const CustomerProblem.of(
                            CustomerProblemKind.couldNotVerifyConversation,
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
              (m) => !rows(
                p['messages'],
              ).any((current) => current['id'] == m['id']),
            ),
            ...rows(p['messages']),
          ].map(
            (m) => Padding(
              padding: const EdgeInsets.only(bottom: 12),
              child: Panel(
                color: m['authorId'] == s.user?['id']
                    ? SplyzoColors.mintSoft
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
              decoration: InputDecoration(
                label: RequiredLabel(SplyzoLanguageScope.of(c).reply),
              ),
            ),
            const SizedBox(height: 12),
            ActionButton(SplyzoLanguageScope.of(context).sendReply, () async {
              if (text.text.trim().length < 2) {
                throw const CustomerProblem.of(
                  CustomerProblemKind.enterMessage,
                );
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
            throw const CustomerProblem.of(
              CustomerProblemKind.publishedPolicyCouldNotBeReadPlease,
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
            EmptyState(
              SplyzoLanguageScope.of(c).policyUnavailable,
              SplyzoLanguageScope.of(c).publishedPolicyCouldNotFoundRefresh,
              icon: Icons.description_outlined,
              action: ActionButton(
                SplyzoLanguageScope.of(c).retry,
                reload,
              ),
            )
          else
            Panel(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Icon(
                    Icons.description_outlined,
                    color: accent,
                    size: 28,
                  ),
                  const SizedBox(height: 14),
                  SelectableText(
                    field(p, 'title', title),
                    style: Theme.of(c).textTheme.headlineSmall,
                  ),
                  if (p['version'] != null || p['updatedAt'] != null) ...[
                    const SizedBox(height: 8),
                    Text(
                      [
                        if (p['version'] != null)
                          SplyzoLanguageScope.of(c)
                              .documentVersionLine(p['version']),
                        if (p['updatedAt'] != null)
                          SplyzoLanguageScope.of(c).updatedLine(
                              field(p, 'updatedAt').split('T').first),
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
  for (var pageNo = 0; pageNo < 20; pageNo++) {
    final result = page(
      await api.call(path, query: {if (cursor != null) 'cursor': cursor}),
    );
    items.addAll(result.items);
    if (!result.truncated) return items;
    cursor = result.nextCursor;
    if (cursor == null || !seen.add(cursor)) {
      // Capped or repeated cursor: never present a partial list as complete.
      throw const CustomerProblem.of(
        CustomerProblemKind.couldNotLoadAllRecordsPleaseRetry,
      );
    }
  }
  throw const CustomerProblem.of(
    CustomerProblemKind.couldNotLoadAllRecordsPleaseRetry,
  );
}

class ProjectsPage extends StatelessWidget {
  const ProjectsPage({super.key});
  @override
  Widget build(BuildContext c) {
    final s = CustomerScope.of(c);
    return Scaffold(
      appBar: AppBar(
        title: Text(SplyzoLanguageScope.of(c).projectsSites2),
      ),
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
              throw const CustomerProblem.of(
                CustomerProblemKind.yourSessionChangedRefreshToContinue,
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
                project
                    ? SplyzoLanguageScope.of(c).archiveThisProjectQuestion
                    : SplyzoLanguageScope.of(c).deactivateThisSiteQuestion,
                project
                    ? SplyzoLanguageScope.of(c).itsSitesPastOrdersPreserved
                    : SplyzoLanguageScope.of(c).pastOrdersPreservedSiteCheckout,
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
                  site['addressAvailable'] == true && address != null;
              final projectActive = project == null
                  ? site['projectId'] == null
                  : project['status'] == 'ACTIVE';
              return Padding(
                padding: const EdgeInsets.only(top: 10),
                child: Container(
                  key: ValueKey('workspace-site-${site['id']}'),
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: SplyzoColors.mintSoft,
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          const Icon(
                            Icons.location_on_outlined,
                            color: accent,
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
                        Text(
                          SplyzoLanguageScope.of(
                            c,
                          ).deliveryAddressUnavailableRelinkAddressCheckout,
                          style: const TextStyle(color: muted, fontSize: 12),
                        ),
                      const SizedBox(height: 8),
                      Wrap(
                        spacing: 8,
                        runSpacing: 4,
                        children: [
                          StatusPill(active ? 'ACTIVE' : 'ARCHIVED'),
                          Text(
                            !active
                                ? SplyzoLanguageScope.of(
                                    c,
                                  ).availableCheckout
                                : !available
                                    ? SplyzoLanguageScope.of(
                                        c,
                                      ).addressNeedsAttention
                                    : !projectActive
                                        ? SplyzoLanguageScope.of(c)
                                            .projectActive
                                        : SplyzoLanguageScope.of(
                                            c,
                                          ).availableCheckout2,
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
                              !available
                                  ? SplyzoLanguageScope.of(
                                      c,
                                    ).relinkAddress
                                  : SplyzoLanguageScope.of(c).editSite,
                            ),
                          ),
                          if (active)
                            ActionButton(
                              SplyzoLanguageScope.of(c).deactivateSite,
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
                Panel(
                  color: ink,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Icon(
                        Icons.apartment_rounded,
                        color: SplyzoColors.accentSoft,
                        size: 30,
                      ),
                      const SizedBox(height: 12),
                      Text(
                        SplyzoLanguageScope.of(c).everySiteOrganised,
                        style: Theme.of(c).textTheme.headlineSmall?.copyWith(
                              color: Colors.white,
                              fontWeight: FontWeight.w800,
                            ),
                      ),
                      const SizedBox(height: 8),
                      Text(
                        SplyzoLanguageScope.of(
                          c,
                        ).groupConstructionSitesUnderProjectLink,
                        style: const TextStyle(color: Colors.white70),
                      ),
                      const SizedBox(height: 16),
                      Wrap(
                        spacing: 20,
                        runSpacing: 10,
                        children: [
                          Text(
                            SplyzoLanguageScope.of(c).activeProjectsLine(
                              projects
                                  .where((p) => p['status'] == 'ACTIVE')
                                  .length,
                            ),
                            style: const TextStyle(
                              color: Colors.white,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                          Text(
                            SplyzoLanguageScope.of(c).activeSitesLine(
                              sites.where((p) => p['active'] == true).length,
                            ),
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
                ActionButton(
                  SplyzoLanguageScope.of(c).createProject,
                  () => openProject(),
                  icon: Icons.add,
                ),
                if (projects.isEmpty)
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 12),
                    child: Text(
                      SplyzoLanguageScope.of(
                        c,
                      ).nameProjectAddDeliverySiteSelect,
                      style: const TextStyle(color: muted),
                    ),
                  ),
                Section(SplyzoLanguageScope.of(c).projects),
                if (projects.isEmpty)
                  EmptyState(
                    SplyzoLanguageScope.of(c).startFirstProject,
                    SplyzoLanguageScope.of(c)
                        .keepMaterialsOrganisedBuildLocation,
                  ),
                for (final project in projects)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 12),
                    child: Panel(
                      key: ValueKey('workspace-project-${project['id']}'),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              const Icon(Icons.folder_outlined, color: accent),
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
                              StatusPill(field(project, 'status')),
                              Text(
                                SplyzoLanguageScope.of(c).sitesCountLine(sites
                                    .where((site) =>
                                        site['projectId'] == project['id'])
                                    .length),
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
                                ActionButton(
                                  SplyzoLanguageScope.of(c).addSite,
                                  () =>
                                      openSite(projectId: field(project, 'id')),
                                  icon: Icons.add,
                                  tonal: true,
                                ),
                              TextButton(
                                onPressed: () => openProject(project),
                                child: Text(
                                  SplyzoLanguageScope.of(c).editProject,
                                ),
                              ),
                              if (project['status'] != 'ARCHIVED')
                                ActionButton(
                                  SplyzoLanguageScope.of(
                                    c,
                                  ).archiveProject,
                                  () => archive(project, true),
                                  tonal: true,
                                ),
                            ],
                          ),
                        ],
                      ),
                    ),
                  ),
                Section(SplyzoLanguageScope.of(c).independentSites),
                if (independent.isEmpty)
                  Text(
                    SplyzoLanguageScope.of(
                      c,
                    ).sitesWithoutProjectAppearHereShop,
                    style: const TextStyle(color: muted),
                  ),
                for (final site in independent) siteTile(site, null),
                const SizedBox(height: 16),
                ActionButton(
                  SplyzoLanguageScope.of(c).addConstructionSite,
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
      appBar: AppBar(
        title: Text(
          existing == null
              ? SplyzoLanguageScope.of(context).newProject
              : SplyzoLanguageScope.of(context).editProject,
        ),
      ),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.all(20),
          children: [
            Text(
              existing == null
                  ? SplyzoLanguageScope.of(context).startName
                  : SplyzoLanguageScope.of(context).manageProject,
              style: Theme.of(c).textTheme.headlineSmall,
            ),
            const SizedBox(height: 8),
            Text(
              SplyzoLanguageScope.of(
                context,
              ).keepRelatedDeliveryLocationsTogetherPrevious,
              style: const TextStyle(color: muted),
            ),
            const SizedBox(height: 20),
            TextField(
              controller: name,
              maxLength: 200,
              decoration: InputDecoration(
                label: RequiredLabel(SplyzoLanguageScope.of(c).projectName),
                hintText: SplyzoLanguageScope.of(context).eGHomeRenovation,
              ),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: reference,
              maxLength: 100,
              decoration: InputDecoration(
                labelText: SplyzoLanguageScope.of(context).referenceOptional,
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
                decoration: InputDecoration(
                  labelText: SplyzoLanguageScope.of(context).projectStatus,
                ),
                items: ['ACTIVE', 'ON_HOLD', 'COMPLETED', 'ARCHIVED']
                    .map(
                      (v) => DropdownMenuItem(
                        value: v,
                        child: Text(
                          SplyzoLanguageScope.of(context).statusLabel(v),
                        ),
                      ),
                    )
                    .toList(),
                onChanged: (v) {
                  if (v != null) setState(() => status = v);
                },
              ),
            ],
            const SizedBox(height: 20),
            ActionButton(
              SplyzoLanguageScope.of(context).saveProject,
              epoch != s.epoch
                  ? null
                  : () async {
                      if (name.text.trim().isEmpty) {
                        throw const CustomerProblem.of(
                          CustomerProblemKind.enterProjectName,
                        );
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
          ? SplyzoLanguageScope.of(context).newConstructionSite
          : SplyzoLanguageScope.of(context).editConstructionSite,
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
              SplyzoLanguageScope.of(context).setUpDeliveryLocation,
              style: Theme.of(c).textTheme.headlineSmall,
            ),
            const SizedBox(height: 8),
            Text(
              SplyzoLanguageScope.of(
                context,
              ).chooseSavedAddressOptionallyGroupSite,
              style: const TextStyle(color: muted),
            ),
            const SizedBox(height: 20),
            TextField(
              controller: name,
              maxLength: 200,
              decoration: InputDecoration(
                label: RequiredLabel(SplyzoLanguageScope.of(c).siteName),
                hintText: SplyzoLanguageScope.of(context).eGMainHouseBlock,
              ),
            ),
            const SizedBox(height: 15),
            DropdownButtonFormField<String>(
              key: ValueKey('site-address-$selectedAddress'),
              initialValue: selectedAddress,
              isExpanded: true,
              decoration: InputDecoration(
                label:
                    RequiredLabel(SplyzoLanguageScope.of(c).deliveryAddress2),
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
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Text(
                  SplyzoLanguageScope.of(
                    context,
                  ).chooseAvailableDeliveryAddress,
                  style: const TextStyle(color: muted),
                ),
              ),
            TextButton(
              onPressed: () async {
                await Navigator.of(c).push(
                  MaterialPageRoute(builder: (_) => const AddressesPage()),
                );
                if (c.mounted && epoch == s.epoch) await reload();
              },
              child: Text(
                SplyzoLanguageScope.of(context).manageDeliveryAddresses,
              ),
            ),
            const SizedBox(height: 10),
            DropdownButtonFormField<String>(
              key: ValueKey(
                'site-project-$selectedProject-$unavailableProject',
              ),
              initialValue: selectedProject ?? (unavailableProject ? null : ''),
              isExpanded: true,
              decoration: InputDecoration(
                labelText: SplyzoLanguageScope.of(context).projectOptional,
              ),
              items: [
                DropdownMenuItem(
                  value: '',
                  child: Text(SplyzoLanguageScope.of(context).project),
                ),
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
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Text(
                  SplyzoLanguageScope.of(
                    context,
                  ).linkedProjectActiveChooseActiveProject,
                  style: const TextStyle(color: muted),
                ),
              ),
            const SizedBox(height: 15),
            TextField(
              controller: notes,
              maxLength: 2000,
              maxLines: 3,
              decoration: InputDecoration(
                labelText: SplyzoLanguageScope.of(
                  context,
                ).vehicleAccessUnloadingNotesOptional,
              ),
            ),
            if (widget.site != null)
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: Text(SplyzoLanguageScope.of(context).activeSite),
                subtitle: Text(
                  SplyzoLanguageScope.of(
                    context,
                  ).allowSelectionCheckoutEligible,
                ),
                value: active,
                onChanged: (v) => setState(() => active = v),
              ),
            const SizedBox(height: 20),
            ActionButton(
              SplyzoLanguageScope.of(context).saveSite,
              epoch != s.epoch
                  ? null
                  : () async {
                      if (name.text.trim().isEmpty ||
                          selectedAddress == null ||
                          unavailableProject) {
                        throw const CustomerProblem.of(
                          CustomerProblemKind
                              .enterSiteNameChooseAvailableAddressAnd,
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
