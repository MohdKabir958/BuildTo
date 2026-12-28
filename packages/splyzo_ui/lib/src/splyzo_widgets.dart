import 'package:flutter/material.dart';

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
    return ElevatedButton.icon(
      onPressed: busy ? null : onPressed,
      icon: busy
          ? const SizedBox(
              width: 18,
              height: 18,
              child: CircularProgressIndicator(strokeWidth: 2),
            )
          : Icon(icon ?? Icons.arrow_forward_rounded, size: 18),
      label: Text(label),
    );
  }
}

enum SplyzoStatusTone { neutral, success, warning, danger, accent }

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
    final (Color bg, Color fg) = switch (tone) {
      SplyzoStatusTone.success => (
          SplyzoColors.mintSoft,
          SplyzoColors.primaryDark,
        ),
      SplyzoStatusTone.warning => (
          SplyzoColors.warningTint,
          SplyzoColors.warning,
        ),
      SplyzoStatusTone.danger => (SplyzoColors.dangerTint, SplyzoColors.danger),
      SplyzoStatusTone.accent => (SplyzoColors.accentSoft, SplyzoColors.orange),
      SplyzoStatusTone.neutral => (Colors.white, SplyzoColors.textGrey),
    };
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: SplyzoColors.border),
      ),
      child: Text(
        label,
        style: TextStyle(color: fg, fontSize: 12, fontWeight: FontWeight.w700),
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
            child: Icon(icon, color: SplyzoColors.primary, size: 28),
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
    return Card(
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(SplyzoSpace.cardRadius),
        child: Padding(padding: padding, child: child),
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
  });

  final int quantity;
  final ValueChanged<int> onChanged;
  final int min;
  final int? max;

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: BoxDecoration(
        color: SplyzoColors.primaryDark,
        borderRadius: BorderRadius.circular(24),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          IconButton(
            tooltip: 'Decrease quantity',
            onPressed: quantity > min ? () => onChanged(quantity - 1) : null,
            icon: const Icon(Icons.remove, color: Colors.white, size: 18),
          ),
          Text(
            '$quantity',
            style: const TextStyle(
              color: Colors.white,
              fontWeight: FontWeight.w800,
            ),
          ),
          IconButton(
            tooltip: 'Increase quantity',
            onPressed: (max == null || quantity < max!)
                ? () => onChanged(quantity + 1)
                : null,
            icon: const Icon(Icons.add, color: Colors.white, size: 18),
          ),
        ],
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
  Widget build(BuildContext context) {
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
