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
      CustomerProblemKind.turnOnLocationServicesOrSearchManually,
    );
  }
  var permission = await Geolocator.checkPermission();
  if (permission == LocationPermission.denied) {
    permission = await Geolocator.requestPermission();
  }
  if (permission != LocationPermission.always &&
      permission != LocationPermission.whileInUse) {
    throw const CustomerProblem.of(
      CustomerProblemKind.locationPermissionIsUnavailableYouCanSearch,
    );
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
      CustomerProblemKind.couldNotFindIndianDeliveryAddressSearch,
    );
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
          .where((c) => names.contains(field(c, 'name').trim().toLowerCase()))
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
                ? SplyzoLanguageScope.of(context).confirmDeliveryCityPINCode
                : SplyzoLanguageScope.of(
                    context,
                  ).locationFoundCheckDetailsContinuing;
      });
    } catch (e) {
      if (!mounted) return;
      manual();
      setState(
        () => error = e is CustomerProblem
            ? e.localizedMessage(context.splyzo)
            : context.splyzo.couldNotFindYourLocationSearchBy,
      );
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
      DeliveryLocationChoice(
        draft: {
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
        },
      ),
    );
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
                      child: Icon(
                        Icons.location_on_rounded,
                        size: 38,
                        color: accent,
                      ),
                    ),
                  ),
                  const SizedBox(height: 18),
                  Text(
                    searching
                        ? SplyzoLanguageScope.of(context).chooseDeliveryLocation
                        : SplyzoLanguageScope.of(context).gpsTitle,
                    textAlign: TextAlign.center,
                    style: Theme.of(context).textTheme.headlineSmall,
                  ),
                  const SizedBox(height: 10),
                  Text(
                    searching
                        ? SplyzoLanguageScope.of(context)
                            .chooseCityAreaEnterPINCode
                        : SplyzoLanguageScope.of(context).gpsBody,
                    textAlign: TextAlign.center,
                    style: const TextStyle(color: muted),
                  ),
                  if (error != null) ...[
                    const SizedBox(height: 12),
                    Text(
                      error!,
                      textAlign: TextAlign.center,
                      style: const TextStyle(color: muted),
                    ),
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
                              child: CircularProgressIndicator(strokeWidth: 2),
                            )
                          : const Icon(Icons.my_location_rounded),
                      label: Text(
                        locating
                            ? SplyzoLanguageScope.of(context).findingLocation
                            : SplyzoLanguageScope.of(context).gpsUse,
                      ),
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
                                      savedAddresses: true),
                                ),
                        child: Text(
                          SplyzoLanguageScope.of(context).chooseSavedAddress,
                        ),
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
                            child: Text(
                              SplyzoLanguageScope.of(context)
                                  .couldLoadCitiesRetry,
                            ),
                          );
                        }
                        final list = snapshot.data ?? [];
                        if (list.isEmpty) {
                          return Text(
                            SplyzoLanguageScope.of(
                              context,
                            ).deliveryCitiesAvailableYet,
                          );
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
                                decoration: InputDecoration(
                                  labelText:
                                      SplyzoLanguageScope.of(context).city,
                                ),
                                items: list
                                    .map(
                                      (c) => DropdownMenuItem(
                                        value: field(c, 'id'),
                                        child: Text(
                                          field(c, 'name'),
                                          overflow: TextOverflow.ellipsis,
                                        ),
                                      ),
                                    )
                                    .toList(),
                                onChanged: selectCity,
                                validator: (value) => value == null
                                    ? SplyzoLanguageScope.of(context).chooseCity
                                    : null,
                              ),
                              const SizedBox(height: 12),
                              TextFormField(
                                key: const Key('location-locality'),
                                controller: locality,
                                decoration: InputDecoration(
                                  labelText: SplyzoLanguageScope.of(
                                    context,
                                  ).searchAreaEnterLocality,
                                ),
                                onChanged: (_) => setState(() {}),
                                validator: (value) => (value ?? '')
                                        .trim()
                                        .isEmpty
                                    ? SplyzoLanguageScope.of(context).enterArea
                                    : null,
                              ),
                              const SizedBox(height: 12),
                              TextFormField(
                                key: const Key('location-pin'),
                                controller: pin,
                                keyboardType: TextInputType.number,
                                decoration: InputDecoration(
                                  labelText: SplyzoLanguageScope.of(
                                    context,
                                  ).pinCode,
                                ),
                                onChanged: (_) => setState(() {}),
                                validator: (value) => !RegExp(
                                  r'^[1-9]\d{5}$',
                                ).hasMatch((value ?? '').trim())
                                    ? SplyzoLanguageScope.of(context)
                                        .enterValid6DigitPinCode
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
                                          () => areas = loadAreas(cityId!),
                                        ),
                                        child: Text(
                                          SplyzoLanguageScope.of(
                                            context,
                                          ).retryAreaSearch,
                                        ),
                                      );
                                    }
                                    final query =
                                        locality.text.trim().toLowerCase();
                                    final code = pin.text.trim();
                                    final matches =
                                        (snapshot.data ?? []).where((
                                      area,
                                    ) {
                                      final name = field(
                                        area,
                                        'name',
                                      ).toLowerCase();
                                      final pins = area['postalCodes'];
                                      return (query.isEmpty ||
                                              name.contains(query)) &&
                                          (code.isEmpty ||
                                              (pins is List &&
                                                  pins.any(
                                                    (p) =>
                                                        p.toString().startsWith(
                                                              code,
                                                            ),
                                                  )));
                                    });
                                    final matchList = matches.toList();
                                    return Column(
                                      children: [
                                        for (final area in matchList.take(5))
                                          ListTile(
                                            contentPadding: EdgeInsets.zero,
                                            leading: const Icon(
                                              Icons.location_on_outlined,
                                            ),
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
                                          Padding(
                                            padding:
                                                const EdgeInsets.only(top: 8),
                                            child: Text(
                                              SplyzoLanguageScope.of(
                                                context,
                                              ).showingFirstMatchingAreasTypeMore,
                                              key: const Key(
                                                  'area-matches-truncated'),
                                              style: const TextStyle(
                                                color: muted,
                                                fontSize: 12,
                                              ),
                                            ),
                                          ),
                                      ],
                                    );
                                  },
                                ),
                              const SizedBox(height: 12),
                              Text(
                                SplyzoLanguageScope.of(
                                  context,
                                ).checkDeliveryAvailabilityConfirmFullAddress,
                                style:
                                    const TextStyle(color: muted, fontSize: 12),
                              ),
                              if (latitude != null) ...[
                                SwitchListTile(
                                  key: const Key('gps-consent-switch'),
                                  contentPadding: EdgeInsets.zero,
                                  title: Text(
                                    SplyzoLanguageScope.of(
                                      context,
                                    ).gpsConsentSwitch,
                                  ),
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
                                child: Text(
                                  widget.signedIn
                                      ? context.splyzo.continueLabel
                                      : SplyzoLanguageScope.of(
                                          context,
                                        ).signSaveAddress,
                                ),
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
                      child: Text(
                        SplyzoLanguageScope.of(context).backLocationOptions,
                      ),
                    ),
                  TextButton(
                    onPressed: locating ? null : () => Navigator.pop(context),
                    child: Text(SplyzoLanguageScope.of(context).browseNow),
                  ),
                ],
              ),
            ),
          ),
        ),
      );
}
