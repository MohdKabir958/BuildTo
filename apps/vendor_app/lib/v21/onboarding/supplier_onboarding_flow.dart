import 'package:flutter/material.dart';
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
  });
  final SupplierAuthController controller;
  final SupplierApplicationsApi api;
  final VoidCallback onClose;
  final bool leaveWhenApproved;

  /// Returns true when a one-time access check has started. The registration
  /// screen should not paint again while that check is in flight.
  final bool Function()? onApproved;
  @override
  State<SupplierOnboardingFlow> createState() => _SupplierOnboardingFlowState();
}

class _SupplierOnboardingFlowState extends State<SupplierOnboardingFlow> {
  List<SupplierApplicationSummary> applications = const [];
  SupplierApplicationDetail? details;
  bool loading = true, loaded = false, showWizard = false, linking = false;
  String? selectedId, error;
  int generation = 0;
  int draftVersion = 0;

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
          'Your session expired. Please sign in again.',
        SupplierV21Problem.forbidden =>
          'This account is not permitted to access that application.',
        SupplierV21Problem.conflict =>
          'An application with these business details may already exist. Check your applications before trying again.',
        SupplierV21Problem.network =>
          'The request may have reached the server. Refresh to check the result before retrying.',
        _ => 'Could not load supplier applications. Please retry.',
      };
    }
    return 'We could not load your application. Please try again.';
  }

  Future<void> load({String? openId}) async {
    final version = ++generation;
    final session = widget.controller.sessionKey;
    setState(() {
      loading = true;
      error = null;
    });
    try {
      final records = await widget.api.list();
      if (!mounted ||
          version != generation ||
          !sessionOk ||
          session != widget.controller.sessionKey) {
        return;
      }
      if (widget.leaveWhenApproved &&
          widget.controller.stage == SupplierAccessStage.noSupplier &&
          records.any((record) =>
              record.approval == SupplierApplicationStatus.approved)) {
        widget.onApproved?.call();
      }

      final target = openId ??
          selectedId ??
          (!showWizard && widget.leaveWhenApproved && records.isNotEmpty
              ? records.first.id
              : null);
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
      setState(() {
        applications = records;
        details = detail;
        selectedId = detail?.summary.id;
        loaded = true;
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

  @override
  Widget build(BuildContext context) {
    if (!sessionOk) {
      return const Scaffold(
        body: SafeArea(
          child: Center(
            child: BuildToStatePanel(
              title: 'Secure account required',
              message:
                  'Sign in again before viewing your private applications.',
              icon: Icons.lock_outline_rounded,
            ),
          ),
        ),
      );
    }
    return Scaffold(
      appBar: AppBar(
        title: Text(showWizard ? 'Register your business' : 'My applications'),
        leading: IconButton(
          tooltip: showWizard || details != null ? 'Back' : 'Sign out',
          onPressed: () {
            if (showWizard) {
              setState(() => showWizard = false);
            } else if (details != null) {
              setState(() {
                details = null;
                selectedId = null;
              });
            } else {
              widget.onClose();
            }
          },
          icon: Icon(
            showWizard || details != null
                ? Icons.arrow_back_rounded
                : Icons.logout_rounded,
          ),
        ),
        actions: [
          IconButton(
            tooltip: 'Refresh applications',
            onPressed: loading ? null : () => load(),
            icon: const Icon(Icons.refresh_rounded),
          ),
        ],
      ),
      body: SafeArea(
        child: BuildToPageWidth(
          child: ListView(
            padding: const EdgeInsets.fromLTRB(20, 12, 20, 36),
            children: [
              const Center(child: BuildToBrandMark()),
              const SizedBox(height: 20),
              _NavyBanner(email: widget.controller.signedInEmail),
              const SizedBox(height: 22),
              if (loading) ...[
                const LinearProgressIndicator(),
                const SizedBox(height: 16),
              ],
              if (error != null) ...[
                BuildToStatePanel(
                  title: 'Please try again',
                  message: error!,
                  icon: Icons.wifi_off_rounded,
                ),
                const SizedBox(height: 12),
                OutlinedButton.icon(
                  onPressed: loading ? null : () => load(),
                  icon: const Icon(Icons.refresh_rounded),
                  label: const Text('Try again'),
                ),
              ],
              if (loaded) ...[
                // Retain the form even while viewing status or refreshing.
                // It is disposed only when this account's onboarding ends.
                Offstage(
                  offstage: !showWizard,
                  child: SupplierRegistrationWizard(
                    key: ValueKey(draftVersion),
                    email: widget.controller.signedInEmail,
                    cancel: () => setState(() => showWizard = false),
                    submit: widget.api.submit,
                    completed: (submitted) {
                      setState(() {
                        showWizard = false;
                        draftVersion++;
                        selectedId = submitted.id;
                        details =
                            SupplierApplicationDetail(submitted, const []);
                        applications = [submitted, ...applications];
                      });
                      load(openId: submitted.id);
                    },
                  ),
                ),
                if (!showWizard && details != null) ...[
                  _ReviewDetail(
                    detail: details!,
                    onRefresh: () => load(openId: details!.summary.id),
                    onRecheckAccess: () {
                      widget.onApproved?.call();
                    },
                    onLinkEvidence: linking ? null : () => linkMedia(details!),
                  ),
                  const SizedBox(height: 18),
                  OutlinedButton.icon(
                    onPressed: () => setState(() {
                      details = null;
                      selectedId = null;
                    }),
                    icon: const Icon(Icons.list_alt_outlined),
                    label: const Text('All applications'),
                  ),
                ] else if (!showWizard) ...[
                  BuildToSectionHeading(
                    title: applications.isEmpty
                        ? 'Become a Splyzo supplier'
                        : 'Your applications',
                    subtitle: applications.isEmpty
                        ? 'Tell us about your business. We will review your application and update its status here.'
                        : 'Open an application to see its latest status.',
                  ),
                  const SizedBox(height: 16),
                  if (applications.isEmpty) ...[
                    const _StepStatus(
                      'Business details',
                      'Add your business name and contact details.',
                      false,
                    ),
                    const _StepStatus(
                      'Business address',
                      'Tell us where your business is located.',
                      false,
                    ),
                    const _StepStatus(
                      'Submit for approval',
                      'Check your details and send your application.',
                      false,
                    ),
                  ],
                  for (final app in applications) ...[
                    BuildToCard(
                      child: ListTile(
                        contentPadding: EdgeInsets.zero,
                        leading: const Icon(
                          Icons.storefront_outlined,
                          color: BuildToPalette.navy,
                        ),
                        title: Text(app.displayName),
                        subtitle: Text(app.approval.label),
                        trailing: const Icon(Icons.chevron_right_rounded),
                        onTap: loading ? null : () => load(openId: app.id),
                      ),
                    ),
                    const SizedBox(height: 10),
                  ],
                ],
                if (!showWizard) ...[
                  const SizedBox(height: 20),
                  BuildToPrimaryButton(
                    label: applications.isEmpty
                        ? 'Start application'
                        : 'Submit another application',
                    icon: Icons.add_business_outlined,
                    onPressed: () => setState(() => showWizard = true),
                  ),
                ],
              ],
            ],
          ),
        ),
      ),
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
            colors: [BuildToPalette.navyDeep, BuildToPalette.navy],
          ),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Row(
              children: [
                Icon(Icons.verified_user_outlined,
                    color: BuildToPalette.orange),
                SizedBox(width: 10),
                Expanded(
                  child: Text(
                    'SPLYZO SUPPLIER',
                    style: TextStyle(
                      color: Colors.white,
                      fontSize: 12,
                      fontWeight: FontWeight.w800,
                      letterSpacing: 1.2,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            const Text(
              'Your supplier application',
              style: TextStyle(
                color: Colors.white,
                fontSize: 22,
                fontWeight: FontWeight.w800,
              ),
            ),
            const SizedBox(height: 8),
            Text(
              email == null || email!.isEmpty
                  ? 'Register your business to get started.'
                  : email!,
              style: const TextStyle(color: Color(0xFFE1EDFA), fontSize: 12),
            ),
          ],
        ),
      );
}

class _ReviewDetail extends StatelessWidget {
  const _ReviewDetail({
    required this.detail,
    required this.onRefresh,
    required this.onRecheckAccess,
    required this.onLinkEvidence,
  });
  final SupplierApplicationDetail detail;
  final VoidCallback onRefresh, onRecheckAccess;
  final VoidCallback? onLinkEvidence;
  @override
  Widget build(BuildContext context) {
    final application = detail.summary;
    final (statusLabel, statusStyle) = switch (application.approval) {
      SupplierApplicationStatus.draft => ('Draft', BuildToStatus.neutral),
      SupplierApplicationStatus.pending => (
          'Pending review',
          BuildToStatus.pending,
        ),
      SupplierApplicationStatus.underReview => (
          'Under review',
          BuildToStatus.warning,
        ),
      SupplierApplicationStatus.approved => ('Approved', BuildToStatus.success),
      SupplierApplicationStatus.rejected => ('Rejected', BuildToStatus.danger),
      SupplierApplicationStatus.suspended => (
          'Suspended',
          BuildToStatus.danger,
        ),
    };
    final canLink = [
      SupplierApplicationStatus.pending,
      SupplierApplicationStatus.underReview,
      SupplierApplicationStatus.rejected,
    ].contains(application.approval);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        BuildToCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const BuildToSectionHeading(title: 'Application progress'),
              const SizedBox(height: 14),
              Text(
                application.displayName,
                style: Theme.of(context).textTheme.headlineSmall,
              ),
              const SizedBox(height: 10),
              BuildToStatusChip(label: statusLabel, status: statusStyle),
              const SizedBox(height: 16),
              const _StepStatus(
                'Application received',
                'Your registration was submitted.',
                true,
              ),
              _StepStatus(
                'Business evidence review',
                'Splyzo verifies your documents.',
                application.approval == SupplierApplicationStatus.underReview ||
                    application.approval == SupplierApplicationStatus.approved,
              ),
              _StepStatus(
                'Admin approval',
                'Your supplier dashboard opens after approval.',
                application.approval == SupplierApplicationStatus.approved,
              ),
              const SizedBox(height: 10),
              if (application.approval == SupplierApplicationStatus.approved)
                BuildToPrimaryButton(
                  label: 'Open supplier dashboard',
                  onPressed: onRecheckAccess,
                  icon: Icons.shield_outlined,
                )
              else
                OutlinedButton.icon(
                  onPressed: onRefresh,
                  icon: const Icon(Icons.refresh_rounded),
                  label: const Text('Refresh review status'),
                ),
            ],
          ),
        ),
        const SizedBox(height: 22),
        const BuildToSectionHeading(
          title: 'Your documents',
          subtitle: 'You can add supporting documents here.',
        ),
        const SizedBox(height: 12),
        _EvidenceCard(
          type: SupplierEvidenceType.businessRegistration,
          documents: detail.documents,
        ),
        if (application.gstRegistration.needsGstin) ...[
          const SizedBox(height: 10),
          _EvidenceCard(
            type: SupplierEvidenceType.gstCertificate,
            documents: detail.documents,
          ),
        ],
        const SizedBox(height: 14),
        const BuildToCard(
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(Icons.lock_outline_rounded, color: BuildToPalette.navy),
              SizedBox(width: 12),
              Expanded(
                child: Text(
                  'Upload a PDF, JPEG or PNG document up to 10 MB. '
                  'Your documents stay private and are checked by an independent reviewer.',
                ),
              ),
            ],
          ),
        ),
        if (canLink) ...[
          const SizedBox(height: 14),
          OutlinedButton.icon(
            onPressed: onLinkEvidence,
            icon: const Icon(Icons.attach_file_rounded),
            label: const Text('Upload verification document'),
          ),
        ],
      ],
    );
  }
}

class _StepStatus extends StatelessWidget {
  const _StepStatus(this.title, this.note, this.complete);
  final String title, note;
  final bool complete;
  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 9),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Icon(
              complete
                  ? Icons.check_circle_rounded
                  : Icons.radio_button_unchecked,
              color: complete ? BuildToPalette.success : BuildToPalette.muted,
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(title, style: Theme.of(context).textTheme.titleMedium),
                  Text(note, style: Theme.of(context).textTheme.bodySmall),
                ],
              ),
            ),
          ],
        ),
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
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Icon(
                Icons.description_outlined,
                color: BuildToPalette.navy,
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  type.title,
                  style: Theme.of(context).textTheme.titleMedium,
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          BuildToStatusChip(label: label, status: status),
          if (last?.reviewNote?.trim().isNotEmpty == true) ...[
            const SizedBox(height: 10),
            Text(
              'Reviewer feedback: ${last!.reviewNote!}',
              style: Theme.of(context).textTheme.bodyMedium,
            ),
          ],
        ],
      ),
    );
  }
}
