import 'package:flutter/material.dart';
import 'package:splyzo_ui/splyzo_ui.dart';
import '../api/supplier_v21_api.dart';
import '../auth/supplier_auth_controller.dart';
import '../design/buildto_components.dart';
import '../design/buildto_theme.dart';
import 'supplier_application_models.dart';
import 'supplier_applications_api.dart';
import 'supplier_registration_wizard.dart';
import 'supplier_evidence_link_sheet.dart';

/// Applicant-only registration and status workspace. Every server response is
/// checked against the current Clerk session by the S02 parent gate.
class SupplierOnboardingFlow extends StatefulWidget {
  const SupplierOnboardingFlow({
    super.key,
    required this.controller,
    required this.api,
    required this.onClose,
    this.leaveWhenApproved = false,
    this.onApproved,
    this.registrationProgress,
  });
  final SupplierAuthController controller;
  final SupplierApplicationsApi api;
  final VoidCallback onClose;
  final bool leaveWhenApproved;
  final SupplierRegistrationProgress? registrationProgress;

  /// Returns true when a one-time access check has started. The registration
  /// screen should not paint again while that check is in flight.
  final bool Function()? onApproved;
  @override
  State<SupplierOnboardingFlow> createState() => _SupplierOnboardingFlowState();
}

class _SupplierOnboardingFlowState extends State<SupplierOnboardingFlow> {
  List<SupplierApplicationSummary> applications = const [];
  SupplierApplicationDetail? details;
  bool loading = true, showWizard = false, linking = false;
  String? selectedId, error;
  int generation = 0;
  bool submitting = false;
  bool confirmingExit = false;

  bool get sessionOk =>
      widget.controller.sessionKey != null &&
      (widget.controller.stage == SupplierAccessStage.authorized ||
          widget.controller.stage == SupplierAccessStage.noSupplier);

  @override
  void initState() {
    super.initState();
    load();
  }

  @override
  void dispose() {
    generation++;
    super.dispose();
  }

  String errorMessage(Object e) {
    if (e is SupplierV21Exception) {
      return switch (e.problem) {
        SupplierV21Problem.authentication =>
          'Your Clerk session expired. Please sign in again.',
        SupplierV21Problem.forbidden =>
          'This account is not permitted to access that application.',
        SupplierV21Problem.conflict =>
          'The server rejected a duplicate or conflicting action. Refresh and review before retrying.',
        SupplierV21Problem.network =>
          'The request may have reached the server. Refresh to check the result before retrying.',
        _ => 'Could not load supplier applications. Please retry.',
      };
    }
    return 'The application response could not be verified. No approval or access is assumed.';
  }

  Future<void> load({String? openId}) async {
    if (submitting || (showWizard && openId == null)) return;
    final version = ++generation;
    final session = widget.controller.sessionKey;
    setState(() {
      loading = true;
      error = null;
      details = null;
      showWizard = false;
    });
    try {
      final records = await widget.api.list();
      final target = openId ?? selectedId;
      SupplierApplicationDetail? detail;
      if (target != null && records.any((record) => record.id == target)) {
        detail = await widget.api.detail(target);
      }
      if (!mounted ||
          version != generation ||
          !sessionOk ||
          session != widget.controller.sessionKey) {
        return;
      }
      final approved =
          detail?.summary.approval == SupplierApplicationStatus.approved ||
              records.any((record) =>
                  record.approval == SupplierApplicationStatus.approved);
      if (approved &&
          widget.leaveWhenApproved &&
          widget.controller.stage == SupplierAccessStage.noSupplier &&
          (widget.onApproved?.call() ?? false)) {
        return;
      }
      if (!mounted ||
          version != generation ||
          !sessionOk ||
          session != widget.controller.sessionKey) {
        return;
      }
      setState(() {
        applications = records;
        details = detail;
        selectedId = detail?.summary.id;
        showWizard = records.isEmpty;
        loading = false;
      });
    } catch (e) {
      if (!mounted ||
          version != generation ||
          !sessionOk ||
          session != widget.controller.sessionKey) {
        return;
      }
      setState(() {
        error = errorMessage(e);
        loading = false;
      });
    }
  }

  Future<void> linkMedia(SupplierApplicationDetail current) async {
    if (linking || !sessionOk) return;
    final session = widget.controller.sessionKey;
    final selection = await showModalBottomSheet<PrivateEvidenceSelection>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (_) =>
          PrivateEvidenceLinkSheet(upload: widget.api.uploadEvidence),
    );
    if (!mounted ||
        !sessionOk ||
        session != widget.controller.sessionKey ||
        selection == null) {
      return;
    }
    setState(() {
      linking = true;
      error = null;
    });
    try {
      await widget.api.attachExistingEvidence(
        supplierId: current.summary.id,
        mediaId: selection.mediaId,
        type: selection.type,
      );
      if (!mounted || !sessionOk || session != widget.controller.sessionKey) {
        return;
      }
      await load(openId: current.summary.id);
    } catch (failure) {
      if (!mounted || !sessionOk || session != widget.controller.sessionKey) {
        return;
      }
      setState(() => error = errorMessage(failure));
    } finally {
      if (mounted) setState(() => linking = false);
    }
  }

  Future<void> resubmit(SupplierApplicationDetail current) async {
    if (linking || !sessionOk || !current.canResubmit) return;
    final session = widget.controller.sessionKey;
    final strings = context.splyzo;
    var note = '';
    var displayName = current.summary.displayName;
    var legalName = current.summary.legalName;
    var phone = current.contactPhone ?? '';
    var gst = current.summary.gstRegistration;
    var gstin = current.summary.gstin ?? '';
    var line1 = current.billingAddress['line1'] ?? '';
    var line2 = current.billingAddress['line2'] ?? '';
    var city = current.billingAddress['city'] ?? '';
    var stateName = current.billingAddress['state'] ?? '';
    var pinCode = current.billingAddress['pinCode'] ?? '';
    bool valid() =>
        note.trim().length >= 8 &&
        displayName.trim().length >= 3 &&
        legalName.trim().length >= 3 &&
        SupplierRegistrationDraft.validatePhone(phone) == null &&
        SupplierRegistrationDraft.validateGstin(gstin, gst) == null &&
        line1.trim().length >= 5 &&
        city.trim().length >= 2 &&
        stateName.trim().length >= 2 &&
        SupplierRegistrationDraft.validatePinCode(pinCode) == null;
    final correction = await showDialog<String>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (context, setDialogState) {
          Widget field(String label, String value, ValueChanged<String> onChanged,
                  {TextInputType? keyboard}) =>
              Padding(
                padding: const EdgeInsets.only(bottom: 12),
                child: TextFormField(
                  initialValue: value,
                  keyboardType: keyboard,
                  decoration: InputDecoration(labelText: label),
                  onChanged: (v) => setDialogState(() => onChanged(v)),
                ),
              );
          return AlertDialog(
            title: Text(strings.fixAndResend),
            content: SingleChildScrollView(
                child: Column(mainAxisSize: MainAxisSize.min, children: [
              Text(strings.correctionHelp),
              const SizedBox(height: 12),
              field(strings.shopName, displayName, (v) => displayName = v),
              field(strings.legalName, legalName, (v) => legalName = v),
              field(strings.mobileNumber, phone, (v) => phone = v,
                  keyboard: TextInputType.phone),
              DropdownButtonFormField<SupplierGstRegistration>(
                initialValue: gst,
                decoration: InputDecoration(labelText: strings.gstType),
                items: SupplierGstRegistration.values
                    .map((g) => DropdownMenuItem(
                          value: g,
                          child: Text(switch (g) {
                            SupplierGstRegistration.regular =>
                              strings.gstRegular,
                            SupplierGstRegistration.composition =>
                              strings.gstComposition,
                            SupplierGstRegistration.unregistered =>
                              strings.gstUnregistered,
                            SupplierGstRegistration.exempt =>
                              strings.gstExempt,
                          }),
                        ))
                    .toList(),
                onChanged: (g) => setDialogState(() => gst = g ?? gst),
              ),
              const SizedBox(height: 12),
              if (gst.needsGstin)
                field(strings.gstNumber, gstin, (v) => gstin = v),
              field(strings.addressLine1, line1, (v) => line1 = v),
              field(strings.addressLine2, line2, (v) => line2 = v),
              field(strings.city, city, (v) => city = v),
              field(strings.stateName, stateName, (v) => stateName = v),
              field(strings.pinCode, pinCode, (v) => pinCode = v,
                  keyboard: TextInputType.number),
              TextField(
                maxLength: 400,
                maxLines: 4,
                decoration: InputDecoration(
                  labelText: strings.whatFixed,
                  helperText: strings.whatFixedHelp,
                ),
                onChanged: (value) => setDialogState(() => note = value),
              ),
            ])),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(dialogContext),
                child: Text(strings.cancel),
              ),
              FilledButton(
                onPressed: valid()
                    ? () => Navigator.pop(dialogContext, note.trim())
                    : null,
                child: Text(strings.sendAgain),
              ),
            ],
          );
        },
      ),
    );
    if (!mounted ||
        correction == null ||
        !sessionOk ||
        session != widget.controller.sessionKey) {
      return;
    }
    setState(() {
      linking = true;
      error = null;
    });
    try {
      await widget.api.resubmit(current.summary.id, correction, edits: {
        'displayName': displayName.trim(),
        'legalName': legalName.trim(),
        'contactPhone': SupplierRegistrationDraft.normalizePhone(phone),
        'gstRegistration': gst.apiValue,
        'gstin': gst.needsGstin ? gstin.trim().toUpperCase() : null,
        'billingAddress': <String, String>{
          'line1': line1.trim(),
          if (line2.trim().isNotEmpty) 'line2': line2.trim(),
          'city': city.trim(),
          'state': stateName.trim(),
          'pinCode': pinCode.trim(),
        },
      });
      if (!mounted || !sessionOk || session != widget.controller.sessionKey) {
        return;
      }
      await load(openId: current.summary.id);
    } catch (failure) {
      if (mounted && sessionOk && session == widget.controller.sessionKey) {
        setState(() => error = errorMessage(failure));
      }
    } finally {
      if (mounted) setState(() => linking = false);
    }
  }

  Future<void> leaveRegistration({bool close = false}) async {
    if (submitting || confirmingExit) return;
    if (showWizard) {
      confirmingExit = true;
      final discard = await showDialog<bool>(
        context: context,
        builder: (dialog) => AlertDialog(
          title: const Text('Discard registration?'),
          content: const Text('Your unsaved business details will be lost.'),
          actions: [
            TextButton(
                onPressed: () => Navigator.pop(dialog, false),
                child: const Text('Keep editing')),
            FilledButton(
                onPressed: () => Navigator.pop(dialog, true),
                child: const Text('Discard')),
          ],
        ),
      );
      confirmingExit = false;
      if (!mounted || discard != true) return;
      widget.registrationProgress?.clear();
      setState(() => showWizard = false);
    }
    if (close && mounted) widget.onClose();
  }

  Future<SupplierApplicationSummary> submitDraft(
      SupplierRegistrationDraft draft) async {
    setState(() => submitting = true);
    try {
      return await widget.api.submit(draft);
    } finally {
      if (mounted) setState(() => submitting = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    if (!sessionOk) {
      return const Scaffold(
        body: SafeArea(
            child: Center(
                child: BuildToStatePanel(
          title: 'Secure account required',
          message: 'Sign in again before viewing your private applications.',
          icon: Icons.lock_outline_rounded,
        ))),
      );
    }
    final pending = applications.any((a) =>
        a.approval == SupplierApplicationStatus.pending ||
        a.approval == SupplierApplicationStatus.underReview);
    return Scaffold(
      appBar: AppBar(
        title: const Text('Supplier registration'),
        leading: IconButton(
            tooltip: context.splyzo.back,
            onPressed: submitting ? null : () => leaveRegistration(close: true),
            icon: const Icon(Icons.arrow_back_rounded)),
        actions: [
          IconButton(
              tooltip: context.splyzo.refreshApplications,
              onPressed:
                  loading || showWizard || submitting ? null : () => load(),
              icon: const Icon(Icons.refresh_rounded))
        ],
      ),
      body: SafeArea(
          child: BuildToPageWidth(
              child: loading
                  ? const Center(child: CircularProgressIndicator())
                  : RefreshIndicator(
                      onRefresh: load,
                      child: ListView(
                        padding: const EdgeInsets.fromLTRB(20, 20, 20, 36),
                        children: [
                          const BuildToSectionHeading(
                            title: 'Grow with Splyzo',
                            subtitle:
                                'Register your construction-material business and follow independent verification.',
                          ),
                          const SizedBox(height: 18),
                          _NavyBanner(email: widget.controller.signedInEmail),
                          const SizedBox(height: 22),
                          if (error != null) ...[
                            BuildToCard(
                                child: Row(children: [
                              const Icon(Icons.error_outline,
                                  color: BuildToPalette.danger),
                              const SizedBox(width: 10),
                              Expanded(child: Text(error!)),
                            ])),
                            const SizedBox(height: 14),
                          ],
                          if (showWizard)
                            SupplierRegistrationWizard(
                              email: widget.controller.signedInEmail,
                              progress: widget.registrationProgress,
                              cancel: () => leaveRegistration(),
                              submit: submitDraft,
                              completed: (submitted) {
                                if (!mounted) return;
                                widget.registrationProgress?.clear();
                                setState(() => selectedId = submitted.id);
                                load(openId: submitted.id);
                              },
                            )
                          else if (details != null) ...[
                            _ReviewDetail(
                                detail: details!,
                                onRefresh: () =>
                                    load(openId: details!.summary.id),
                                onRecheckAccess: widget.controller.refresh,
                                onLinkEvidence:
                                    linking ? null : () => linkMedia(details!),
                                onResubmit:
                                    linking ? null : () => resubmit(details!)),
                            const SizedBox(height: 18),
                            OutlinedButton.icon(
                                onPressed: () {
                                  setState(() {
                                    details = null;
                                    selectedId = null;
                                  });
                                },
                                icon: const Icon(Icons.list_alt_outlined),
                                label: const Text('All applications')),
                          ] else ...[
                            const BuildToSectionHeading(
                                title: 'Your applications'),
                            const SizedBox(height: 12),
                            if (applications.isEmpty)
                              const BuildToStatePanel(
                                  title: 'No application yet',
                                  message:
                                      'Start with your verified business and GST information. '
                                      'Only Splyzo operations can approve a supplier.',
                                  icon: Icons.storefront_outlined),
                            for (final app in applications) ...[
                              BuildToCard(
                                  child: ListTile(
                                contentPadding: EdgeInsets.zero,
                                leading: const Icon(Icons.domain_rounded,
                                    color: BuildToPalette.navy),
                                title: Text(app.displayName,
                                    style: Theme.of(context)
                                        .textTheme
                                        .titleMedium),
                                subtitle: Text(app.approval.name
                                    .toUpperCase()
                                    .replaceAll('UNDERREVIEW', 'UNDER REVIEW')),
                                trailing:
                                    const Icon(Icons.chevron_right_rounded),
                                onTap: () => load(openId: app.id),
                              )),
                              const SizedBox(height: 10),
                            ],
                            const SizedBox(height: 20),
                            if (!pending)
                              BuildToPrimaryButton(
                                  label: 'Start supplier application',
                                  icon: Icons.add_business_rounded,
                                  onPressed: () =>
                                      setState(() => showWizard = true))
                            else
                              const BuildToCard(
                                  child: Text(
                                'An application is awaiting review. Open it to track progress. '
                                'The backend prevents another pending application for this owner.',
                              )),
                          ],
                        ],
                      )))),
    );
  }
}

class _NavyBanner extends StatelessWidget {
  const _NavyBanner({this.email});
  final String? email;
  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.all(20),
        decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(20),
            gradient: const LinearGradient(
                colors: [BuildToPalette.navyDeep, BuildToPalette.navy])),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          const Row(children: [
            Icon(Icons.verified_user_outlined, color: BuildToPalette.orange),
            SizedBox(width: 10),
            Expanded(
                child: Text('SPLYZO SUPPLIER',
                    style: TextStyle(
                        color: Colors.white,
                        fontSize: 12,
                        fontWeight: FontWeight.w800,
                        letterSpacing: 1.2))),
          ]),
          const SizedBox(height: 12),
          const Text('Build your business with confidence.',
              style: TextStyle(
                  color: Colors.white,
                  fontSize: 22,
                  fontWeight: FontWeight.w800)),
          const SizedBox(height: 8),
          Text(
              email == null || email!.isEmpty
                  ? 'A verified Clerk email is required.'
                  : 'Verified contact: ${email!}',
              style: const TextStyle(color: Colors.white, fontSize: 12)),
        ]),
      );
}

class _ReviewDetail extends StatelessWidget {
  const _ReviewDetail(
      {required this.detail,
      required this.onRefresh,
      required this.onRecheckAccess,
      required this.onLinkEvidence,
      required this.onResubmit});
  final SupplierApplicationDetail detail;
  final VoidCallback onRefresh, onRecheckAccess;
  final VoidCallback? onLinkEvidence, onResubmit;
  @override
  Widget build(BuildContext context) {
    final application = detail.summary;
    final (statusLabel, statusStyle) = switch (application.approval) {
      SupplierApplicationStatus.draft => ('Draft', BuildToStatus.neutral),
      SupplierApplicationStatus.pending => (
          'Pending review',
          BuildToStatus.pending
        ),
      SupplierApplicationStatus.underReview => (
          'Under review',
          BuildToStatus.warning
        ),
      SupplierApplicationStatus.changesRequested => (
          'Sudhaar chahiye',
          BuildToStatus.warning
        ),
      SupplierApplicationStatus.approved => ('Approved', BuildToStatus.success),
      SupplierApplicationStatus.rejected => ('Rejected', BuildToStatus.danger),
      SupplierApplicationStatus.suspended => (
          'Suspended',
          BuildToStatus.danger
        ),
    };
    final canLink = [
      SupplierApplicationStatus.pending,
      SupplierApplicationStatus.underReview,
      SupplierApplicationStatus.changesRequested,
      SupplierApplicationStatus.rejected,
    ].contains(application.approval);
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      BuildToCard(
          child:
              Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        const BuildToSectionHeading(title: 'Application progress'),
        const SizedBox(height: 14),
        Text(application.displayName,
            style: Theme.of(context).textTheme.headlineSmall),
        const SizedBox(height: 10),
        BuildToStatusChip(label: statusLabel, status: statusStyle),
        if (application.approval == SupplierApplicationStatus.rejected ||
            application.approval ==
                SupplierApplicationStatus.changesRequested) ...[
          const SizedBox(height: 12),
          Text(detail.supplierFeedback ?? context.splyzo.adminMessageMissing),
          const SizedBox(height: 8),
          Text(context.splyzo.correctionHelp),
          if (detail.canResubmit)
            OutlinedButton(
              onPressed: onResubmit,
              child: Text(context.splyzo.fixAndResend),
            ),
        ],
        if ((application.approval == SupplierApplicationStatus.pending ||
                application.approval ==
                    SupplierApplicationStatus.underReview) &&
            detail.requiredDocuments.any((t) => !detail.documents.any((d) =>
                d.type.apiValue == t && d.status.name != 'rejected'))) ...[
          const SizedBox(height: 12),
          BuildToStatePanel(
            title: context.splyzo.documentsNext,
            icon: Icons.warning_amber_rounded,
            message: context.splyzo.documentChecklist,
          ),
        ],
        const SizedBox(height: 16),
        const _StepStatus(
            'Application received', 'Your registration was submitted.', true),
        _StepStatus(
            'Business evidence review',
            'Splyzo verifies your documents.',
            application.approval == SupplierApplicationStatus.underReview ||
                application.approval == SupplierApplicationStatus.approved),
        _StepStatus(
            'Independent approval',
            'Only an approved supplier receives business access.',
            application.approval == SupplierApplicationStatus.approved),
        const SizedBox(height: 10),
        if (application.approval == SupplierApplicationStatus.approved)
          BuildToPrimaryButton(
              label: 'Verify active supplier access',
              onPressed: onRecheckAccess,
              icon: Icons.shield_outlined)
        else
          OutlinedButton.icon(
              onPressed: onRefresh,
              icon: const Icon(Icons.refresh_rounded),
              label: const Text('Refresh review status')),
      ])),
      const SizedBox(height: 22),
      const BuildToSectionHeading(
        title: 'Document checklist',
        subtitle:
            'Actual reviewer decisions. Private media object keys are never displayed.',
      ),
      const SizedBox(height: 12),
      _EvidenceCard(
          type: SupplierEvidenceType.businessRegistration,
          documents: detail.documents),
      if (detail.requiredDocuments.contains('GST_CERTIFICATE') ||
          (detail.requiredDocuments.isEmpty &&
              application.gstRegistration.needsGstin)) ...[
        const SizedBox(height: 10),
        _EvidenceCard(
            type: SupplierEvidenceType.gstCertificate,
            documents: detail.documents),
      ],
      const SizedBox(height: 14),
      const BuildToCard(
          child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Icon(Icons.lock_outline_rounded, color: BuildToPalette.navy),
        SizedBox(width: 12),
        Expanded(
            child: Text('Upload a PDF, JPEG or PNG document up to 10 MB. '
                'Your documents stay private and are checked by an independent reviewer.')),
      ])),
      if (canLink) ...[
        const SizedBox(height: 14),
        OutlinedButton.icon(
            onPressed: onLinkEvidence,
            icon: const Icon(Icons.attach_file_rounded),
            label: const Text('Upload verification document')),
      ],
    ]);
  }
}

class _StepStatus extends StatelessWidget {
  const _StepStatus(this.title, this.note, this.complete);
  final String title, note;
  final bool complete;
  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 9),
        child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Icon(
              complete
                  ? Icons.check_circle_rounded
                  : Icons.radio_button_unchecked,
              color: complete ? BuildToPalette.success : BuildToPalette.muted),
          const SizedBox(width: 12),
          Expanded(
              child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                Text(title, style: Theme.of(context).textTheme.titleMedium),
                Text(note, style: Theme.of(context).textTheme.bodySmall),
              ])),
        ]),
      );
}

class _EvidenceCard extends StatelessWidget {
  const _EvidenceCard({required this.type, required this.documents});
  final SupplierEvidenceType type;
  final List<SupplierEvidenceReview> documents;
  @override
  Widget build(BuildContext context) {
    final matching = documents.where((d) => d.type == type).toList()
      ..sort((a, b) => b.createdAt.compareTo(a.createdAt));
    final last = matching.isEmpty ? null : matching.first;
    final (label, status) = switch (last?.status) {
      SupplierEvidenceStatus.verified => ('Verified', BuildToStatus.success),
      SupplierEvidenceStatus.rejected => ('Rejected', BuildToStatus.danger),
      SupplierEvidenceStatus.expired => ('Expired', BuildToStatus.danger),
      SupplierEvidenceStatus.uploaded => ('Received', BuildToStatus.pending),
      SupplierEvidenceStatus.pending => ('Pending', BuildToStatus.pending),
      SupplierEvidenceStatus.reviewed => ('Reviewed', BuildToStatus.pending),
      null => ('Not attached', BuildToStatus.neutral),
    };
    return BuildToCard(
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Row(children: [
        const Icon(Icons.description_outlined, color: BuildToPalette.navy),
        const SizedBox(width: 10),
        Expanded(
            child: Text(type.title,
                style: Theme.of(context).textTheme.titleMedium)),
      ]),
      const SizedBox(height: 10),
      BuildToStatusChip(label: label, status: status),
      if (last?.reviewNote?.trim().isNotEmpty == true) ...[
        const SizedBox(height: 10),
        Text('Reviewer feedback: ${last!.reviewNote!}',
            style: Theme.of(context).textTheme.bodyMedium),
      ],
    ]));
  }
}
