import 'package:flutter/material.dart';

import 'splyzo_language.dart';
import 'splyzo_theme.dart';

/// Deduplicated Fresh Green widgets shared by customer and supplier apps.
/// Presentation only. Callers supply real data and real actions; there is
/// no demo data, fallback, auth, or API logic in this package.

class SplyzoResponsiveBody extends StatelessWidget {
  const SplyzoResponsiveBody({super.key, required this.child, this.padding});

  final Widget child;
  final EdgeInsetsGeometry? padding;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(
          maxWidth: SplyzoSpace.maxContentWidth,
        ),
        child: Padding(
          padding: padding ?? const EdgeInsets.all(SplyzoSpace.md),
          child: child,
        ),
      ),
    );
  }
}

class SplyzoSectionTitle extends StatelessWidget {
  const SplyzoSectionTitle({
    super.key,
    required this.title,
    this.subtitle,
    this.actionLabel,
    this.onAction,
  });

  final String title;
  final String? subtitle;
  final String? actionLabel;
  final VoidCallback? onAction;

  @override
  Widget build(BuildContext context) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Container(
          height: 20,
          width: 4,
          decoration: BoxDecoration(
            color: SplyzoColors.orangeDark,
            borderRadius: BorderRadius.circular(4),
          ),
        ),
        const SizedBox(width: 9),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(title, style: Theme.of(context).textTheme.titleLarge),
              if (subtitle != null) ...[
                const SizedBox(height: 2),
                Text(subtitle!, style: Theme.of(context).textTheme.bodySmall),
              ],
            ],
          ),
        ),
        if (actionLabel != null && onAction != null)
          TextButton(onPressed: onAction, child: Text(actionLabel!)),
      ],
    );
  }
}

class SplyzoPrimaryButton extends StatelessWidget {
  const SplyzoPrimaryButton({
    super.key,
    required this.label,
    required this.onPressed,
    this.icon,
    this.busy = false,
  });

  final String label;
  final VoidCallback? onPressed;
  final IconData? icon;
  final bool busy;

  @override
  Widget build(BuildContext context) {
    final enabled = !busy && onPressed != null;
    return Semantics(
      label: busy ? '$label, ${context.splyzo.loading}' : label,
      button: true,
      enabled: enabled,
      liveRegion: busy,
      onTap: enabled ? onPressed : null,
      child: ExcludeSemantics(
        child: ElevatedButton(
          onPressed: enabled ? onPressed : null,
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            mainAxisSize: MainAxisSize.min,
            children: [
              if (busy) ...[
                const SizedBox(
                  width: 18,
                  height: 18,
                  child: CircularProgressIndicator(
                    strokeWidth: 2,
                    color: Colors.white,
                  ),
                ),
                const SizedBox(width: 8),
              ] else if (icon != null) ...[
                Icon(icon, size: 18),
                const SizedBox(width: 8),
              ],
              Flexible(child: Text(label, textAlign: TextAlign.center)),
            ],
          ),
        ),
      ),
    );
  }
}

enum SplyzoStatusTone { neutral, success, pending, warning, danger, accent }

/// Tone for a server status code. Pending is blue (distinct from amber
/// warning); unknown codes are neutral, never green/success.
SplyzoStatusTone splyzoStatusTone(String status) =>
    switch (status.trim().toUpperCase()) {
      'APPROVED' ||
      'ACCEPTED' ||
      'CONFIRMED' ||
      'DELIVERED' ||
      'FULFILLED' ||
      'COMPLETED' ||
      'RESOLVED' ||
      'SUCCEEDED' ||
      'CAPTURED' ||
      'PAID' ||
      'COD_VERIFIED' ||
      'PROCESSED' ||
      'SOURCED' ||
      'ACTIVE' ||
      'DEFAULT' =>
        SplyzoStatusTone.success,
      'PENDING' ||
      'PLACED' ||
      'CREATED' ||
      'NEW' ||
      'OPEN' ||
      'IN_PROGRESS' ||
      'UNDER_REVIEW' ||
      'PROCESSING' ||
      'WAITING_CUSTOMER' ||
      'REQUESTED' ||
      'SUBMITTED' ||
      'AUTHORIZED' ||
      'COD_DUE' ||
      'COD_RECORDED_UNVERIFIED' =>
        SplyzoStatusTone.pending,
      'PARTIALLY_DELIVERED' ||
      'PARTIALLY_FULFILLED' ||
      'CAPTURED_NEEDS_REVIEW' ||
      'MANUAL_REVIEW' ||
      'ON_HOLD' ||
      'DUPLICATE' =>
        SplyzoStatusTone.warning,
      'CANCELLED' ||
      'REJECTED' ||
      'DECLINED' ||
      'FAILED' ||
      'EXPIRED' =>
        SplyzoStatusTone.danger,
      'PACKED' ||
      'DISPATCHED' ||
      'SHIPPED' ||
      'OUT_FOR_DELIVERY' =>
        SplyzoStatusTone.accent,
      _ => SplyzoStatusTone.neutral,
    };

class SplyzoStatusChip extends StatelessWidget {
  const SplyzoStatusChip({
    super.key,
    required this.label,
    this.tone = SplyzoStatusTone.neutral,
  });

  final String label;
  final SplyzoStatusTone tone;

  @override
  Widget build(BuildContext context) {
    final (Color bg, Color fg, IconData icon) = switch (tone) {
      SplyzoStatusTone.success => (
          SplyzoColors.mintSoft,
          SplyzoColors.primaryDark,
          Icons.check_circle_outline,
        ),
      SplyzoStatusTone.pending => (
          SplyzoColors.pendingTint,
          SplyzoColors.pending,
          Icons.schedule_rounded,
        ),
      SplyzoStatusTone.warning => (
          SplyzoColors.warningTint,
          SplyzoColors.warning,
          Icons.info_outline,
        ),
      SplyzoStatusTone.danger => (
          SplyzoColors.dangerTint,
          SplyzoColors.danger,
          Icons.error_outline,
        ),
      SplyzoStatusTone.accent => (
          SplyzoColors.accentSoft,
          SplyzoColors.orangeDark,
          Icons.star_outline,
        ),
      SplyzoStatusTone.neutral => (
          Colors.white,
          SplyzoColors.textGrey,
          Icons.remove_circle_outline,
        ),
    };
    return Semantics(
      label: '$label ${context.splyzo.statusSuffix}',
      excludeSemantics: true,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
        decoration: BoxDecoration(
          color: bg,
          borderRadius: BorderRadius.circular(50),
          border: Border.all(color: SplyzoColors.border),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, color: fg, size: 15),
            const SizedBox(width: 5),
            Flexible(
              child: Text(
                label,
                style: TextStyle(
                  color: fg,
                  fontSize: 12,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class SplyzoEmptyState extends StatelessWidget {
  const SplyzoEmptyState({
    super.key,
    required this.title,
    required this.message,
    this.icon = Icons.inbox_outlined,
    this.actionLabel,
    this.onAction,
  });

  final String title;
  final String message;
  final IconData icon;
  final String? actionLabel;
  final VoidCallback? onAction;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 32, horizontal: 16),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          CircleAvatar(
            radius: 28,
            backgroundColor: SplyzoColors.mintSoft,
            child: Icon(icon, color: SplyzoColors.primaryText, size: 28),
          ),
          const SizedBox(height: 14),
          Text(
            title,
            textAlign: TextAlign.center,
            style: Theme.of(context).textTheme.titleMedium,
          ),
          const SizedBox(height: 6),
          Text(
            message,
            textAlign: TextAlign.center,
            style: Theme.of(context).textTheme.bodySmall,
          ),
          if (actionLabel != null && onAction != null) ...[
            const SizedBox(height: 16),
            SplyzoPrimaryButton(label: actionLabel!, onPressed: onAction),
          ],
        ],
      ),
    );
  }
}

class SplyzoWhiteCard extends StatelessWidget {
  const SplyzoWhiteCard({
    super.key,
    required this.child,
    this.padding = const EdgeInsets.all(SplyzoSpace.md),
    this.onTap,
  });

  final Widget child;
  final EdgeInsetsGeometry padding;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final content = Padding(padding: padding, child: child);
    return Card(
      child: onTap == null
          ? content
          : InkWell(
              onTap: onTap,
              borderRadius: BorderRadius.circular(SplyzoSpace.cardRadius),
              child: content,
            ),
    );
  }
}

class SplyzoQuantityStepper extends StatelessWidget {
  const SplyzoQuantityStepper({
    super.key,
    required this.quantity,
    required this.onChanged,
    this.min = 0,
    this.max,
    this.unit,
  });

  final int quantity;
  final ValueChanged<int> onChanged;
  final int min;
  final int? max;
  final String? unit;

  @override
  Widget build(BuildContext context) {
    final strings = context.splyzo;
    final label = unit == null ? '$quantity' : '$quantity $unit';
    return Semantics(
      container: true,
      label: '${strings.quantity}: $label',
      child: Container(
        decoration: BoxDecoration(
          color: SplyzoColors.primaryDark,
          borderRadius: BorderRadius.circular(28),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            IconButton(
              tooltip: strings.decreaseQuantity,
              constraints: const BoxConstraints(minWidth: 52, minHeight: 52),
              onPressed: quantity > min ? () => onChanged(quantity - 1) : null,
              icon: const Icon(Icons.remove, color: Colors.white, size: 22),
            ),
            Semantics(
              liveRegion: true,
              label: '${strings.quantity}: $label',
              child: ExcludeSemantics(
                child: Text(
                  label,
                  style: const TextStyle(
                    color: Colors.white,
                    fontWeight: FontWeight.w800,
                    fontSize: 16,
                  ),
                ),
              ),
            ),
            IconButton(
              tooltip: strings.increaseQuantity,
              constraints: const BoxConstraints(minWidth: 52, minHeight: 52),
              onPressed: (max == null || quantity < max!)
                  ? () => onChanged(quantity + 1)
                  : null,
              icon: const Icon(Icons.add, color: Colors.white, size: 22),
            ),
          ],
        ),
      ),
    );
  }
}

class SplyzoShimmerBox extends StatefulWidget {
  const SplyzoShimmerBox({super.key, this.height = 16, this.width});

  final double height;
  final double? width;

  @override
  State<SplyzoShimmerBox> createState() => _SplyzoShimmerBoxState();
}

class _SplyzoShimmerBoxState extends State<SplyzoShimmerBox>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1100),
  )..repeat(reverse: true);

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Semantics(
        label: context.splyzo.loading,
        child: ExcludeSemantics(child: _box(context)),
      );

  Widget _box(BuildContext context) {
    if (MediaQuery.disableAnimationsOf(context)) {
      return Container(
        height: widget.height,
        width: widget.width,
        decoration: BoxDecoration(
          color: SplyzoColors.mintSoft,
          borderRadius: BorderRadius.circular(8),
        ),
      );
    }
    return AnimatedBuilder(
      animation: _controller,
      builder: (context, child) =>
          Opacity(opacity: 0.45 + (_controller.value * 0.4), child: child),
      child: Container(
        height: widget.height,
        width: widget.width,
        decoration: BoxDecoration(
          color: SplyzoColors.mintSoft,
          borderRadius: BorderRadius.circular(8),
        ),
      ),
    );
  }
}

/// Header/earnings gradient card from the Fresh Green supplier design.
class SplyzoGradientCard extends StatelessWidget {
  const SplyzoGradientCard({super.key, required this.child, this.padding});

  final Widget child;
  final EdgeInsetsGeometry? padding;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: padding ?? const EdgeInsets.all(SplyzoSpace.lg),
      decoration: BoxDecoration(
        gradient: SplyzoColors.freshGradient,
        borderRadius: BorderRadius.circular(SplyzoSpace.cardRadius),
        boxShadow: const [
          BoxShadow(
            color: SplyzoColors.shadow,
            blurRadius: 16,
            offset: Offset(0, 6),
          ),
        ],
      ),
      child: child,
    );
  }
}
