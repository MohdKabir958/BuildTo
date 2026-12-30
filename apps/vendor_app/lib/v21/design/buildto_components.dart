import 'package:flutter/material.dart';
import 'package:kraveo_ui/kraveo_ui.dart' show BrandConfig;
import 'package:splyzo_ui/splyzo_ui.dart';

/// Adapter only (Neo B4): canonical widgets live in packages/splyzo_ui.
/// Old names kept for existing screens; no duplicate implementation here.
class BuildToBrandMark extends StatelessWidget {
  const BuildToBrandMark({super.key, this.compact = false});
  final bool compact;
  @override
  Widget build(BuildContext context) => Semantics(
        label: BrandConfig.name,
        child: Image.asset(
          BrandConfig.logoAsset,
          package: 'kraveo_ui',
          width: compact ? 48 : 64,
          height: compact ? 48 : 64,
          fit: BoxFit.contain,
        ),
      );
}

class BuildToCard extends StatelessWidget {
  const BuildToCard({
    super.key,
    required this.child,
    this.padding = const EdgeInsets.all(16),
  });
  final Widget child;
  final EdgeInsetsGeometry padding;
  @override
  Widget build(BuildContext context) =>
      SplyzoWhiteCard(padding: padding, child: child);
}

class BuildToPrimaryButton extends StatelessWidget {
  const BuildToPrimaryButton({
    super.key,
    required this.label,
    this.icon,
    this.onPressed,
    this.busy = false,
  });
  final String label;
  final IconData? icon;
  final VoidCallback? onPressed;
  final bool busy;
  @override
  Widget build(BuildContext context) =>
      // Canonical semantics (label retained while busy, localized busy
      // suffix) live in SplyzoPrimaryButton; do not fork them here.
      SplyzoPrimaryButton(
        label: label,
        icon: icon,
        busy: busy,
        onPressed: onPressed,
      );
}

enum BuildToStatus { success, pending, warning, danger, neutral }

class BuildToStatusChip extends StatelessWidget {
  const BuildToStatusChip({
    super.key,
    required this.label,
    required this.status,
  });
  final String label;
  final BuildToStatus status;
  @override
  Widget build(BuildContext context) {
    // Canonical chip for every tone (pending has its own blue token there);
    // no local English "status" suffix is added here.
    return SplyzoStatusChip(
      label: label,
      tone: switch (status) {
        BuildToStatus.success => SplyzoStatusTone.success,
        BuildToStatus.pending => SplyzoStatusTone.pending,
        BuildToStatus.warning => SplyzoStatusTone.warning,
        BuildToStatus.danger => SplyzoStatusTone.danger,
        BuildToStatus.neutral => SplyzoStatusTone.neutral,
      },
    );
  }
}

class BuildToSectionHeading extends StatelessWidget {
  const BuildToSectionHeading({super.key, required this.title, this.subtitle});
  final String title;
  final String? subtitle;
  @override
  Widget build(BuildContext context) =>
      SplyzoSectionTitle(title: title, subtitle: subtitle);
}

class BuildToStatePanel extends StatelessWidget {
  const BuildToStatePanel({
    super.key,
    required this.title,
    required this.message,
    this.icon = Icons.inventory_2_outlined,
    this.actionLabel,
    this.onAction,
  });
  final String title;
  final String message;
  final IconData icon;
  final String? actionLabel;
  final VoidCallback? onAction;
  @override
  Widget build(BuildContext context) => BuildToCard(
        child: SplyzoEmptyState(
          title: title,
          message: message,
          icon: icon,
          actionLabel: actionLabel,
          onAction: onAction,
        ),
      );
}

class BuildToPageWidth extends StatelessWidget {
  const BuildToPageWidth({super.key, required this.child});
  final Widget child;
  @override
  Widget build(BuildContext context) =>
      SplyzoResponsiveBody(padding: EdgeInsets.zero, child: child);
}

/// Read-only skeleton never presents fake order or financial values.
class BuildToSkeleton extends StatelessWidget {
  const BuildToSkeleton({super.key, this.height = 72});
  final double height;
  @override
  Widget build(BuildContext context) => SplyzoShimmerBox(height: height);
}

/// Bare spinners must announce a localized loading state (live region),
/// never appear as an unlabelled progress node to assistive tech.
class BuildToLoadingIndicator extends StatelessWidget {
  const BuildToLoadingIndicator({super.key});
  @override
  Widget build(BuildContext context) => Semantics(
        label: context.splyzo.loading,
        liveRegion: true,
        child: const ExcludeSemantics(child: CircularProgressIndicator()),
      );
}

class BuildToLoadingBar extends StatelessWidget {
  const BuildToLoadingBar({super.key});
  @override
  Widget build(BuildContext context) => Semantics(
        label: context.splyzo.loading,
        liveRegion: true,
        child: const ExcludeSemantics(child: LinearProgressIndicator()),
      );
}
