import 'package:flutter/material.dart';
import 'package:splyzo_ui/splyzo_ui.dart';
import 'package:flutter/services.dart';
import 'package:geolocator/geolocator.dart';

import 'customer_api.dart';
import 'customer_design.dart';

class DeliveryLocationChoice {
  const DeliveryLocationChoice({this.draft, this.savedAddresses = false});
  final Data? draft;
  final bool savedAddresses;
}

typedef LocationLookup = Future<Data> Function();

Future<Data> lookupCurrentDeliveryLocation() async {
  if (!await Geolocator.isLocationServiceEnabled()) {
    throw const CustomerProblem.of(
        CustomerProblemKind.turnOnLocationServicesOrSearchManually);
  }
  var permission = await Geolocator.checkPermission();
  if (permission == LocationPermission.denied) {
    permission = await Geolocator.requestPermission();
  }
  if (permission != LocationPermission.always &&
      permission != LocationPermission.whileInUse) {
    throw const CustomerProblem.of(
        CustomerProblemKind.locationPermissionIsUnavailableYouCanSearch);
  }
  final position = await Geolocator.getCurrentPosition(
    desiredAccuracy: LocationAccuracy.high,
    timeLimit: const Duration(seconds: 15),
  );
  final value = await const MethodChannel('in.buildto.customer/location')
      .invokeMethod<Object?>('reverseLocation', {
    'latitude': position.latitude,
    'longitude': position.longitude,
  }).timeout(const Duration(seconds: 12));
  final result = object(value);
  if (result.isEmpty || field(result, 'countryCode').toUpperCase() != 'IN') {
    throw const CustomerProblem.of(
        CustomerProblemKind.couldNotFindIndianDeliveryAddressSearch);
  }
  return {
    ...result,
    'latitude': position.latitude.toStringAsFixed(6),
    'longitude': position.longitude.toStringAsFixed(6),
    'gpsAccuracyM': position.accuracy.toStringAsFixed(1),
    'gpsCapturedAt': position.timestamp.toUtc().toIso8601String(),
  };
}

class DeliveryLocationDialog extends StatefulWidget {
  const DeliveryLocationDialog({
    super.key,
    required this.api,
    required this.signedIn,
    this.lookup = lookupCurrentDeliveryLocation,
  });
  final CustomerApi api;
  final bool signedIn;
  final LocationLookup lookup;

  @override
  State<DeliveryLocationDialog> createState() => _DeliveryLocationDialogState();
}

class _DeliveryLocationDialogState extends State<DeliveryLocationDialog> {
  final locality = TextEditingController();
  final pin = TextEditingController();
  final form = GlobalKey<FormState>();
  Future<List<Data>>? cities;
  Future<List<Data>>? areas;
  String? cityId, error, latitude, longitude, gpsPin, gpsLocality;
  String? gpsAccuracyM, gpsCapturedAt;
  bool gpsConsent = false;
  bool searching = false, locating = false;

  Future<List<Data>> loadCities() async =>
      widget.api.allPages('/api/v2/delivery/cities', authenticated: false);

  Future<List<Data>> loadAreas(String id) async => widget.api.allPages(
        '/api/v2/delivery/areas',
        authenticated: false,
        query: {'cityId': id},
      );

  void manual() {
    setState(() {
      searching = true;
      gpsConsent = false;
      latitude = null;
      longitude = null;
      gpsAccuracyM = null;
      gpsCapturedAt = null;
      cities ??= loadCities();
    });
  }

  Future<void> current() async {
    if (locating) return;
    setState(() {
      locating = true;
      error = null;
    });
    try {
      final found = await widget.lookup();
      final available = await (cities ??= loadCities());
      if (!mounted) return;
      final names = {
        field(found, 'city').trim().toLowerCase(),
        field(found, 'district').trim().toLowerCase(),
      }..remove('');
      final matches = available
          .where(
            (c) => names.contains(field(c, 'name').trim().toLowerCase()),
          )
          .toList();
      final accuracy = double.tryParse(field(found, 'gpsAccuracyM'));
      final weak = accuracy == null || accuracy > 500;
      setState(() {
        searching = true;
        cityId = matches.length == 1 ? field(matches.single, 'id') : null;
        areas = cityId == null ? null : loadAreas(cityId!);
        locality.text = field(found, 'locality');
        // Weak GPS is not saved: user types/confirms the address instead.
        latitude = weak ? null : field(found, 'latitude');
        longitude = weak ? null : field(found, 'longitude');
        gpsAccuracyM = weak ? null : field(found, 'gpsAccuracyM');
        gpsCapturedAt = weak ? null : field(found, 'gpsCapturedAt');
        gpsConsent = !weak;
        gpsLocality = locality.text;
        final code = field(found, 'postalCode');
        pin.text = RegExp(r'^[1-9]\d{5}$').hasMatch(code) ? code : '';
        gpsPin = pin.text;
        error = weak
            ? SplyzoLanguageScope.of(context).gpsWeak
            : cityId == null
                ? 'Confirm your delivery city and PIN code.'
                : 'Location found. Check the details before continuing.';
      });
    } catch (e) {
      if (!mounted) return;
      manual();
      setState(() => error = e is CustomerProblem
          ? e.localizedMessage(context.splyzo)
          : context.splyzo.couldNotFindYourLocationSearchBy);
    } finally {
      if (mounted) setState(() => locating = false);
    }
  }

  void selectCity(String? id) {
    if (cityId == id) return;
    setState(() {
      cityId = id;
      areas = id == null ? null : loadAreas(id);
      locality.clear();
      pin.clear();
      gpsConsent = false;
      latitude = null;
      longitude = null;
      gpsAccuracyM = null;
      gpsCapturedAt = null;
      error = null;
    });
  }

  void submit() {
    if (form.currentState?.validate() != true || cityId == null) return;
    Navigator.pop(
        context,
        DeliveryLocationChoice(draft: {
          'cityId': cityId,
          'locality': locality.text.trim(),
          'postalCode': pin.text.trim(),
          if (latitude != null &&
              latitude!.isNotEmpty &&
              longitude != null &&
              longitude!.isNotEmpty &&
              pin.text.trim() == gpsPin &&
              locality.text.trim() == gpsLocality &&
              gpsConsent &&
              gpsAccuracyM != null &&
              gpsCapturedAt != null) ...{
            'latitude': latitude,
            'longitude': longitude,
            'gpsConsent': true,
            'gpsAccuracyM': gpsAccuracyM,
            'gpsCapturedAt': gpsCapturedAt,
          },
        }));
  }

  @override
  void dispose() {
    locality.dispose();
    pin.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => PopScope(
        canPop: !locating,
        child: Dialog(
          insetPadding:
              const EdgeInsets.symmetric(horizontal: 22, vertical: 24),
          shape:
              RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
          backgroundColor: Colors.white,
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 430),
            child: SingleChildScrollView(
              padding: const EdgeInsets.all(24),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  const Align(
                    child: CircleAvatar(
                      radius: 33,
                      backgroundColor: SplyzoColors.mintSoft,
                      child: Icon(Icons.location_on_rounded,
                          size: 38, color: accent),
                    ),
                  ),
                  const SizedBox(height: 18),
                  Text(
                      searching
                          ? 'Choose delivery location'
                          : SplyzoLanguageScope.of(context).gpsTitle,
                      textAlign: TextAlign.center,
                      style: Theme.of(context).textTheme.headlineSmall),
                  const SizedBox(height: 10),
                  Text(
                      searching
                          ? 'Choose your city and area or enter your PIN code.'
                          : SplyzoLanguageScope.of(context).gpsBody,
                      textAlign: TextAlign.center,
                      style: const TextStyle(color: muted)),
                  if (error != null) ...[
                    const SizedBox(height: 12),
                    Text(error!,
                        textAlign: TextAlign.center,
                        style: const TextStyle(color: muted)),
                  ],
                  const SizedBox(height: 20),
                  if (!searching) ...[
                    FilledButton.icon(
                      style: FilledButton.styleFrom(backgroundColor: ink),
                      onPressed: locating ? null : current,
                      icon: locating
                          ? const SizedBox(
                              width: 18,
                              height: 18,
                              child: CircularProgressIndicator(strokeWidth: 2))
                          : const Icon(Icons.my_location_rounded),
                      label: Text(locating
                          ? 'Finding your location…'
                          : SplyzoLanguageScope.of(context).gpsUse),
                    ),
                    const SizedBox(height: 10),
                    OutlinedButton.icon(
                      onPressed: locating ? null : manual,
                      icon: const Icon(Icons.search_rounded),
                      label: Text(SplyzoLanguageScope.of(context).gpsNo),
                    ),
                    if (widget.signedIn)
                      TextButton(
                        onPressed: locating
                            ? null
                            : () => Navigator.pop(
                                context,
                                const DeliveryLocationChoice(
                                    savedAddresses: true)),
                        child: const Text('Choose a saved address'),
                      ),
                  ] else
                    FutureBuilder<List<Data>>(
                      future: cities,
                      builder: (context, snapshot) {
                        if (snapshot.connectionState != ConnectionState.done) {
                          return const Center(
                              child: CircularProgressIndicator());
                        }
                        if (snapshot.hasError) {
                          return OutlinedButton(
                            onPressed: () =>
                                setState(() => cities = loadCities()),
                            child: const Text('Could not load cities. Retry'),
                          );
                        }
                        final list = snapshot.data ?? [];
                        if (list.isEmpty) {
                          return const Text(
                              'No delivery cities are available yet.');
                        }
                        return Form(
                          key: form,
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              DropdownButtonFormField<String>(
                                key: ValueKey(cityId),
                                initialValue: list.any((c) => c['id'] == cityId)
                                    ? cityId
                                    : null,
                                isExpanded: true,
                                decoration:
                                    const InputDecoration(labelText: 'City'),
                                items: list
                                    .map((c) => DropdownMenuItem(
                                          value: field(c, 'id'),
                                          child: Text(field(c, 'name'),
                                              overflow: TextOverflow.ellipsis),
                                        ))
                                    .toList(),
                                onChanged: selectCity,
                                validator: (value) =>
                                    value == null ? 'Choose your city' : null,
                              ),
                              const SizedBox(height: 12),
                              TextFormField(
                                key: const Key('location-locality'),
                                controller: locality,
                                decoration: const InputDecoration(
                                    labelText: 'Search area or enter locality'),
                                onChanged: (_) => setState(() {}),
                                validator: (value) =>
                                    (value ?? '').trim().isEmpty
                                        ? 'Enter your area'
                                        : null,
                              ),
                              const SizedBox(height: 12),
                              TextFormField(
                                key: const Key('location-pin'),
                                controller: pin,
                                keyboardType: TextInputType.number,
                                decoration: const InputDecoration(
                                    labelText: 'PIN code'),
                                onChanged: (_) => setState(() {}),
                                validator: (value) => !RegExp(r'^[1-9]\d{5}$')
                                        .hasMatch((value ?? '').trim())
                                    ? 'Enter a valid 6-digit PIN code'
                                    : null,
                              ),
                              if (areas != null)
                                FutureBuilder<List<Data>>(
                                  future: areas,
                                  builder: (context, snapshot) {
                                    if (snapshot.connectionState !=
                                        ConnectionState.done) {
                                      return const LinearProgressIndicator();
                                    }
                                    if (snapshot.hasError) {
                                      return TextButton(
                                        onPressed: () => setState(
                                            () => areas = loadAreas(cityId!)),
                                        child: const Text('Retry area search'),
                                      );
                                    }
                                    final query =
                                        locality.text.trim().toLowerCase();
                                    final code = pin.text.trim();
                                    final matches =
                                        (snapshot.data ?? []).where((area) {
                                      final name =
                                          field(area, 'name').toLowerCase();
                                      final pins = area['postalCodes'];
                                      return (query.isEmpty ||
                                              name.contains(query)) &&
                                          (code.isEmpty ||
                                              (pins is List &&
                                                  pins.any((p) => p
                                                      .toString()
                                                      .startsWith(code))));
                                    });
                                    final matchList = matches.toList();
                                    return Column(
                                      children: [
                                        for (final area in matchList.take(5))
                                          ListTile(
                                            contentPadding: EdgeInsets.zero,
                                            leading: const Icon(
                                                Icons.location_on_outlined),
                                            title: Text(field(area, 'name')),
                                            onTap: () => setState(() {
                                              locality.text =
                                                  field(area, 'name');
                                              final pins = area['postalCodes'];
                                              if (pins is List &&
                                                  pins.length == 1) {
                                                pin.text =
                                                    pins.single.toString();
                                              }
                                            }),
                                          ),
                                        if (matchList.length > 5)
                                          const Padding(
                                            padding: EdgeInsets.only(top: 8),
                                            child: Text(
                                              'Showing the first 5 matching areas. Type more of the area name or PIN code to narrow the list.',
                                              key:
                                                  Key('area-matches-truncated'),
                                              style: TextStyle(
                                                  color: muted, fontSize: 12),
                                            ),
                                          ),
                                      ],
                                    );
                                  },
                                ),
                              const SizedBox(height: 12),
                              const Text(
                                'We check delivery availability after you confirm your full address.',
                                style: TextStyle(color: muted, fontSize: 12),
                              ),
                              if (latitude != null) ...[
                                SwitchListTile(
                                  key: const Key('gps-consent-switch'),
                                  contentPadding: EdgeInsets.zero,
                                  title: Text(SplyzoLanguageScope.of(context)
                                      .gpsConsentSwitch),
                                  value: gpsConsent,
                                  onChanged: (v) =>
                                      setState(() => gpsConsent = v),
                                ),
                                if (!gpsConsent)
                                  Text(
                                    SplyzoLanguageScope.of(context)
                                        .gpsDropWarning,
                                    style: const TextStyle(color: muted),
                                  ),
                              ],
                              const SizedBox(height: 12),
                              FilledButton(
                                onPressed: submit,
                                child: Text(widget.signedIn
                                    ? context.splyzo.continueLabel
                                    : 'Sign in to save address'),
                              ),
                            ],
                          ),
                        );
                      },
                    ),
                  if (searching)
                    TextButton(
                      onPressed: () => setState(() {
                        searching = false;
                        error = null;
                      }),
                      child: const Text('Back to location options'),
                    ),
                  TextButton(
                    onPressed: locating ? null : () => Navigator.pop(context),
                    child: const Text('Browse for now'),
                  ),
                ],
              ),
            ),
          ),
        ),
      );
}
