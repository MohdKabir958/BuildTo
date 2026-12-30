import 'package:flutter/material.dart';
import 'package:splyzo_ui/splyzo_ui.dart';
import '../design/buildto_components.dart';
import '../design/buildto_theme.dart';
import 'supplier_application_models.dart';

class SupplierRegistrationProgress {
  final fields = <String, String>{};
  int step = 0;
  SupplierGstRegistration gst = SupplierGstRegistration.regular;

  void clear() {
    fields.clear();
    step = 0;
    gst = SupplierGstRegistration.regular;
  }
}

/// Four-step supplier application with the same navy, amber and card language
/// as the approved Splyzo customer design reference.
class SupplierRegistrationWizard extends StatefulWidget {
  const SupplierRegistrationWizard({
    super.key,
    required this.email,
    required this.submit,
    required this.cancel,
    required this.completed,
    this.progress,
  });
  final String? email;
  final SupplierRegistrationProgress? progress;
  final Future<SupplierApplicationSummary> Function(SupplierRegistrationDraft)
      submit;
  final ValueChanged<SupplierApplicationSummary> completed;
  final VoidCallback cancel;

  @override
  State<SupplierRegistrationWizard> createState() =>
      _SupplierRegistrationWizardState();
}

class _SupplierRegistrationWizardState
    extends State<SupplierRegistrationWizard> {
  final formKey = GlobalKey<FormState>();
  final legalName = TextEditingController();
  final displayName = TextEditingController();
  final phone = TextEditingController();
  final gstin = TextEditingController();
  final line1 = TextEditingController();
  final line2 = TextEditingController();
  final city = TextEditingController();
  final state = TextEditingController();
  final pinCode = TextEditingController();
  SupplierGstRegistration gst = SupplierGstRegistration.regular;
  int step = 0;
  bool busy = false;
  String? error;

  @override
  void initState() {
    super.initState();
    final progress = widget.progress;
    if (progress == null) return;
    step = progress.step;
    gst = progress.gst;
    final fields = {
      'legalName': legalName,
      'displayName': displayName,
      'phone': phone,
      'gstin': gstin,
      'line1': line1,
      'line2': line2,
      'city': city,
      'state': state,
      'pinCode': pinCode,
    };
    for (final entry in fields.entries) {
      entry.value.text = progress.fields[entry.key] ?? '';
      entry.value.addListener(() {
        progress.fields[entry.key] = entry.value.text;
      });
    }
  }

  @override
  void dispose() {
    for (final c in [
      legalName,
      displayName,
      phone,
      gstin,
      line1,
      line2,
      city,
      state,
      pinCode,
    ]) {
      c.dispose();
    }
    super.dispose();
  }

  SupplierRegistrationDraft _draft() {
    final fromDisplay = SupplierRegistrationDraft.slugFromName(
      displayName.text,
    );
    return SupplierRegistrationDraft(
      slug: fromDisplay.isNotEmpty
          ? fromDisplay
          : SupplierRegistrationDraft.slugFromName(legalName.text),
      legalName: legalName.text,
      displayName: displayName.text,
      contactEmail: widget.email ?? '',
      contactPhone: phone.text,
      gstRegistration: gst,
      gstin: gstin.text,
      line1: line1.text,
      line2: line2.text,
      city: city.text,
      state: state.text,
      pinCode: pinCode.text,
    );
  }

  bool _allValid() {
    final d = _draft();
    return (widget.email?.isNotEmpty ?? false) &&
        SupplierRegistrationDraft.validateSlug(d.slug,
                strings: SplyzoLanguageScope.of(context)) ==
            null &&
        SupplierRegistrationDraft.validateRequired(
              d.legalName,
              SplyzoLanguageScope.of(context).legalName2,
              max: 250,
              strings: SplyzoLanguageScope.of(context),
            ) ==
            null &&
        SupplierRegistrationDraft.validateRequired(
              d.displayName,
              SplyzoLanguageScope.of(context).displayName,
              strings: SplyzoLanguageScope.of(context),
            ) ==
            null &&
        SupplierRegistrationDraft.validatePhone(d.contactPhone,
                strings: SplyzoLanguageScope.of(context)) ==
            null &&
        SupplierRegistrationDraft.validateGstin(d.gstin, gst,
                strings: SplyzoLanguageScope.of(context)) ==
            null &&
        SupplierRegistrationDraft.validateRequired(
              d.line1,
              SplyzoLanguageScope.of(context).addressLine1,
              min: 5,
              max: 250,
              strings: SplyzoLanguageScope.of(context),
            ) ==
            null &&
        SupplierRegistrationDraft.validateRequired(
              d.city,
              SplyzoLanguageScope.of(context).city,
              min: 2,
              max: 100,
              strings: SplyzoLanguageScope.of(context),
            ) ==
            null &&
        SupplierRegistrationDraft.validateRequired(
              d.state,
              SplyzoLanguageScope.of(context).stateName,
              min: 2,
              max: 100,
              strings: SplyzoLanguageScope.of(context),
            ) ==
            null &&
        SupplierRegistrationDraft.validatePinCode(d.pinCode,
                strings: SplyzoLanguageScope.of(context)) ==
            null;
  }

  void _next() {
    if (busy) {
      return;
    }
    if (step < 3) {
      if (formKey.currentState?.validate() != true) {
        return;
      }
      if (step == 0 &&
          SupplierRegistrationDraft.validateSlug(_draft().slug,
                  strings: SplyzoLanguageScope.of(context)) !=
              null) {
        setState(
          () => error = context.splyzo.useBusinessNameWithLettersOrNumbers,
        );
        return;
      }
      setState(() {
        step++;
        widget.progress?.step = step;
        error = null;
      });
      return;
    }
    if (!_allValid()) {
      setState(() => error = context.splyzo.oneOrMoreDetailsAreInvalidReview);
      return;
    }
    _submit();
  }

  Future<void> _submit() async {
    if (busy) {
      return;
    }
    setState(() {
      busy = true;
      error = null;
    });
    try {
      final result = await widget.submit(_draft());
      if (!mounted) {
        return;
      }
      widget.completed(result);
    } catch (e) {
      if (!mounted) {
        return;
      }
      setState(() {
        if (e is FormatException) {
          error = context.splyzo
              .unexpectedApplicationResponseRefreshYourApplicationsBefore;
        } else {
          // Network timeouts may occur *after* the server has submitted it.
          // Never automatically retry a POST on an uncertain outcome.
          error = context.splyzo.couldNotConfirmSubmissionReturnToApplications;
        }
      });
    } finally {
      if (mounted) {
        setState(() => busy = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) => BuildToCard(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              SplyzoLanguageScope.of(context).stepLine(step + 1),
              style: const TextStyle(
                color: BuildToPalette.blue,
                fontSize: 12,
                fontWeight: FontWeight.w800,
                letterSpacing: 1,
              ),
            ),
            const SizedBox(height: 10),
            LinearProgressIndicator(
              value: (step + 1) / 4,
              minHeight: 6,
              color: BuildToPalette.orange,
              backgroundColor: BuildToPalette.outline,
              borderRadius: BorderRadius.circular(8),
              semanticsLabel:
                  SplyzoLanguageScope.of(context).stepLine(step + 1),
            ),
            const SizedBox(height: 18),
            Text(
              [
                SplyzoLanguageScope.of(context).yourBusiness,
                SplyzoLanguageScope.of(context).gstAndContact,
                SplyzoLanguageScope.of(context).billingAddress,
                SplyzoLanguageScope.of(context).reviewAndSubmit,
              ][step],
              style: Theme.of(context).textTheme.headlineSmall,
            ),
            const SizedBox(height: 8),
            Text(
              [
                SplyzoLanguageScope.of(context).enterShopBusinessName,
                SplyzoLanguageScope.of(context).tellBusinessRegisteredGst,
                SplyzoLanguageScope.of(context).enterBillingAddress,
                SplyzoLanguageScope.of(context).checkDetailsBeforeSending,
              ][step],
            ),
            const SizedBox(height: 16),
            Form(
              key: formKey,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (step == 0) ...[
                    _Field(
                      label:
                          SplyzoLanguageScope.of(context).registeredLegalName,
                      controller: legalName,
                      validator: (v) =>
                          SupplierRegistrationDraft.validateRequired(
                        v,
                        SplyzoLanguageScope.of(context).legalName2,
                        max: 250,
                        strings: SplyzoLanguageScope.of(context),
                      ),
                    ),
                    _Field(
                      label:
                          SplyzoLanguageScope.of(context).supplierDisplayName,
                      controller: displayName,
                      helper: SplyzoLanguageScope.of(context).nameCustomersSee,
                      validator: (v) =>
                          SupplierRegistrationDraft.validateRequired(
                        v,
                        SplyzoLanguageScope.of(context).displayName,
                        strings: SplyzoLanguageScope.of(context),
                      ),
                    ),
                  ],
                  if (step == 1) ...[
                    Text(
                      SplyzoLanguageScope.of(context).verifiedEmail,
                      style: const TextStyle(fontWeight: FontWeight.w700),
                    ),
                    const SizedBox(height: 6),
                    Text(
                      widget.email ??
                          SplyzoLanguageScope.of(context).verifiedEmailRequired,
                      style: Theme.of(context).textTheme.bodyMedium,
                    ),
                    const SizedBox(height: 16),
                    DropdownButtonFormField<SupplierGstRegistration>(
                      initialValue: gst,
                      isExpanded: true,
                      decoration: InputDecoration(
                        labelText:
                            SplyzoLanguageScope.of(context).gstRegistration,
                      ),
                      items: SupplierGstRegistration.values
                          .map(
                            (value) => DropdownMenuItem(
                              value: value,
                              child: Text(switch (value) {
                                SupplierGstRegistration.regular =>
                                  SplyzoLanguageScope.of(context).regularGST,
                                SupplierGstRegistration.composition =>
                                  SplyzoLanguageScope.of(context)
                                      .compositionScheme,
                                SupplierGstRegistration.unregistered =>
                                  SplyzoLanguageScope.of(context).registeredGST,
                                SupplierGstRegistration.exempt =>
                                  SplyzoLanguageScope.of(context).gstExempt,
                              }),
                            ),
                          )
                          .toList(),
                      onChanged: busy
                          ? null
                          : (value) {
                              if (value != null) {
                                setState(() {
                                  gst = value;
                                  if (!value.needsGstin) gstin.clear();
                                  widget.progress?.gst = value;
                                });
                              }
                            },
                    ),
                    const SizedBox(height: 12),
                    if (gst.needsGstin)
                      _Field(
                        label: SplyzoLanguageScope.of(context).characterGSTIN,
                        controller: gstin,
                        validator: (v) =>
                            SupplierRegistrationDraft.validateGstin(v, gst,
                                strings: SplyzoLanguageScope.of(context)),
                      ),
                    _Field(
                      label: SplyzoLanguageScope.of(context).mobileNumber3,
                      controller: phone,
                      keyboard: TextInputType.phone,
                      helper: SplyzoLanguageScope.of(
                        context,
                      ).enterDigitIndianMobileNumber,
                      validator: (v) => SupplierRegistrationDraft.validatePhone(
                          v,
                          strings: SplyzoLanguageScope.of(context)),
                    ),
                  ],
                  if (step == 2) ...[
                    _Field(
                      label: SplyzoLanguageScope.of(context).billingAddressLine,
                      controller: line1,
                      validator: (v) =>
                          SupplierRegistrationDraft.validateRequired(
                        v,
                        SplyzoLanguageScope.of(context).addressLine1,
                        min: 5,
                        max: 250,
                        strings: SplyzoLanguageScope.of(context),
                      ),
                    ),
                    _Field(
                      label: SplyzoLanguageScope.of(context).addressLine2,
                      controller: line2,
                    ),
                    _Field(
                      label: SplyzoLanguageScope.of(context).city,
                      controller: city,
                      validator: (v) =>
                          SupplierRegistrationDraft.validateRequired(
                        v,
                        SplyzoLanguageScope.of(context).city,
                        min: 2,
                        max: 100,
                        strings: SplyzoLanguageScope.of(context),
                      ),
                    ),
                    _Field(
                      label: SplyzoLanguageScope.of(context).stateName,
                      controller: state,
                      validator: (v) =>
                          SupplierRegistrationDraft.validateRequired(
                        v,
                        SplyzoLanguageScope.of(context).stateName,
                        min: 2,
                        max: 100,
                        strings: SplyzoLanguageScope.of(context),
                      ),
                    ),
                    _Field(
                      label: SplyzoLanguageScope.of(context).digitPIN,
                      controller: pinCode,
                      keyboard: TextInputType.number,
                      validator: (v) =>
                          SupplierRegistrationDraft.validatePinCode(v,
                              strings: SplyzoLanguageScope.of(context)),
                    ),
                  ],
                  if (step == 3) ...[
                    _ReviewValue(
                      SplyzoLanguageScope.of(context).registeredName,
                      legalName.text,
                    ),
                    _ReviewValue(
                      SplyzoLanguageScope.of(context).displayName,
                      displayName.text,
                    ),
                    _ReviewValue(
                      SplyzoLanguageScope.of(context).verifiedEmail2,
                      widget.email ?? 'Unavailable',
                    ),
                    _ReviewValue(
                      SplyzoLanguageScope.of(context).mobileNumber4,
                      SupplierRegistrationDraft.normalizePhone(phone.text),
                    ),
                    _ReviewValue(
                      SplyzoLanguageScope.of(context).gstRegistration,
                      gst.apiValue,
                    ),
                    if (gst.needsGstin)
                      _ReviewValue('GSTIN', gstin.text.toUpperCase()),
                    _ReviewValue(
                      SplyzoLanguageScope.of(context).billingCityPIN,
                      '${city.text}, ${state.text} ${pinCode.text}',
                    ),
                    const SizedBox(height: 12),
                    BuildToStatePanel(
                      title: context.splyzo.documentsNext,
                      icon: Icons.fact_check_outlined,
                      message: context.splyzo.documentChecklist,
                    ),
                  ],
                ],
              ),
            ),
            if (error != null) ...[
              const SizedBox(height: 12),
              Text(error!,
                  style: const TextStyle(color: BuildToPalette.danger)),
            ],
            const SizedBox(height: 18),
            Row(
              children: [
                Expanded(
                  child: OutlinedButton(
                    onPressed: busy
                        ? null
                        : () {
                            if (step == 0) {
                              widget.cancel();
                            } else {
                              setState(() {
                                step--;
                                widget.progress?.step = step;
                                error = null;
                              });
                            }
                          },
                    child: Text(
                      step == 0
                          ? SplyzoLanguageScope.of(context).cancel
                          : SplyzoLanguageScope.of(context).back,
                    ),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: BuildToPrimaryButton(
                    label: step == 3
                        ? SplyzoLanguageScope.of(context).submitApplication
                        : context.splyzo.continueLabel,
                    onPressed: _next,
                    busy: busy,
                  ),
                ),
              ],
            ),
          ],
        ),
      );
}

class _Field extends StatelessWidget {
  const _Field({
    required this.label,
    required this.controller,
    this.validator,
    this.keyboard,
    this.helper,
  });
  final String label;
  final TextEditingController controller;
  final String? helper;
  final TextInputType? keyboard;
  final String? Function(String?)? validator;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(bottom: 14),
        child: TextFormField(
          key: ValueKey('supplier-registration-$label'),
          controller: controller,
          validator: validator,
          keyboardType: keyboard,
          maxLength: 250,
          decoration: InputDecoration(labelText: label, helperText: helper),
        ),
      );
}

class _ReviewValue extends StatelessWidget {
  const _ReviewValue(this.label, this.value);
  final String label, value;
  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(bottom: 12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(label, style: Theme.of(context).textTheme.bodySmall),
            const SizedBox(height: 4),
            Text(value, style: Theme.of(context).textTheme.titleMedium),
          ],
        ),
      );
}
