import 'package:flutter/material.dart';

import 'customer_api.dart';
import 'customer_session.dart';
import 'customer_reference_auth.dart';

/// Splyzo quick-commerce palette: navy headers and primary actions,
/// bright yellow accents and warm surface tints, dark green steppers.
const ink = Color(0xFF071B4C),
    accent = Color(0xFFFFC400),
    paper = Colors.white,
    muted = Color(0xFF5A6472),
    line = Color(0xFFE3EAF3),
    green = Color(0xFF079D62),
    zapYellow = Color(0xFFFFC400),
    zapYellowSoft = Color(0xFFFFF3B3),
    zapSurface = Color(0xFFFFC400),
    stepperGreen = Color(0xFF0B5D3B),
    headerNavy = ink;
ThemeData customerTheme() {
  final scheme = ColorScheme.fromSeed(
    seedColor: zapYellow,
    primary: ink,
    onPrimary: Colors.white,
    secondary: zapYellow,
    onSecondary: ink,
    tertiary: stepperGreen,
    onTertiary: Colors.white,
    surface: Colors.white,
    onSurface: ink,
    surfaceContainerLowest: Colors.white,
    surfaceContainerLow: zapSurface,
    surfaceContainer: const Color(0xFFFFF3B3),
    outline: line,
    outlineVariant: line,
  );
  return ThemeData(
    useMaterial3: true,
    colorScheme: scheme,
    scaffoldBackgroundColor: zapSurface,
    fontFamily: 'packages/kraveo_ui/Jakarta',
    textTheme: const TextTheme(
      headlineLarge: TextStyle(
        fontFamily: 'packages/kraveo_ui/Bricolage',
        fontSize: 30,
        fontWeight: FontWeight.w800,
        height: 1.13,
        color: ink,
      ),
      headlineSmall: TextStyle(
        fontFamily: 'packages/kraveo_ui/Bricolage',
        fontSize: 22,
        fontWeight: FontWeight.w800,
        color: ink,
      ),
      titleLarge: TextStyle(
        fontSize: 18,
        fontWeight: FontWeight.w700,
        color: ink,
      ),
      titleMedium: TextStyle(
        fontSize: 15,
        fontWeight: FontWeight.w700,
        color: ink,
      ),
      bodyMedium: TextStyle(fontSize: 14, height: 1.45, color: ink),
      titleSmall: TextStyle(
        fontSize: 13,
        fontWeight: FontWeight.w700,
        color: ink,
      ),
      labelLarge: TextStyle(
        fontSize: 14,
        fontWeight: FontWeight.w700,
        color: ink,
      ),
      bodySmall: TextStyle(fontSize: 12, height: 1.5, color: muted),
    ),
    appBarTheme: const AppBarTheme(
      backgroundColor: ink,
      foregroundColor: Colors.white,
      surfaceTintColor: Colors.transparent,
      elevation: 0,
      scrolledUnderElevation: 0,
      centerTitle: false,
      iconTheme: IconThemeData(color: Colors.white),
      actionsIconTheme: IconThemeData(color: Colors.white),
      titleTextStyle: TextStyle(
        fontFamily: 'packages/kraveo_ui/Jakarta',
        fontSize: 18,
        fontWeight: FontWeight.w800,
        color: Colors.white,
      ),
    ),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: Colors.white,
      hintStyle: const TextStyle(color: muted, fontSize: 14),
      labelStyle: const TextStyle(color: muted),
      prefixIconColor: muted,
      suffixIconColor: muted,
      contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(12),
        borderSide: const BorderSide(color: line),
      ),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(12),
        borderSide: const BorderSide(color: line),
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(12),
        borderSide: const BorderSide(color: accent, width: 1.6),
      ),
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        backgroundColor: ink,
        foregroundColor: Colors.white,
        disabledBackgroundColor: line,
        disabledForegroundColor: muted,
        minimumSize: const Size(48, 50),
        padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
        textStyle: const TextStyle(
          fontWeight: FontWeight.w800,
          fontSize: 14,
          fontFamily: 'packages/kraveo_ui/Jakarta',
        ),
      ),
    ),
    elevatedButtonTheme: ElevatedButtonThemeData(
      style: ElevatedButton.styleFrom(
        backgroundColor: ink,
        foregroundColor: Colors.white,
        elevation: 0,
        minimumSize: const Size(48, 50),
        padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
        textStyle: const TextStyle(
          fontWeight: FontWeight.w800,
          fontSize: 14,
          fontFamily: 'packages/kraveo_ui/Jakarta',
        ),
      ),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(
        backgroundColor: Colors.white,
        foregroundColor: ink,
        minimumSize: const Size(48, 48),
        padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 11),
        side: const BorderSide(color: line),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
        textStyle: const TextStyle(
          fontWeight: FontWeight.w700,
          fontSize: 14,
          fontFamily: 'packages/kraveo_ui/Jakarta',
        ),
      ),
    ),
    textButtonTheme: TextButtonThemeData(
      style: TextButton.styleFrom(
        foregroundColor: stepperGreen,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
        textStyle: const TextStyle(
          fontWeight: FontWeight.w800,
          fontSize: 13,
          fontFamily: 'packages/kraveo_ui/Jakarta',
        ),
      ),
    ),
    cardTheme: CardThemeData(
      color: Colors.white,
      surfaceTintColor: Colors.transparent,
      elevation: 0,
      margin: EdgeInsets.zero,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
        side: const BorderSide(color: line),
      ),
    ),
    navigationBarTheme: NavigationBarThemeData(
      backgroundColor: Colors.white,
      surfaceTintColor: Colors.transparent,
      indicatorColor: zapYellowSoft,
      height: 56,
      labelBehavior: NavigationDestinationLabelBehavior.alwaysShow,
      iconTheme: WidgetStateProperty.resolveWith(
        (states) => IconThemeData(
          color: states.contains(WidgetState.selected) ? ink : muted,
          size: 24,
        ),
      ),
      labelTextStyle: WidgetStateProperty.resolveWith(
        (states) => TextStyle(
          fontSize: 11,
          fontWeight: states.contains(WidgetState.selected)
              ? FontWeight.w800
              : FontWeight.w500,
          color: states.contains(WidgetState.selected) ? ink : muted,
        ),
      ),
    ),
    chipTheme: ChipThemeData(
      selectedColor: ink,
      backgroundColor: Colors.white,
      checkmarkColor: Colors.white,
      side: const BorderSide(color: line),
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(999)),
      labelStyle: const TextStyle(
        fontFamily: 'packages/kraveo_ui/Jakarta',
        fontSize: 13,
        fontWeight: FontWeight.w600,
        color: ink,
      ),
      secondaryLabelStyle: const TextStyle(
        fontFamily: 'packages/kraveo_ui/Jakarta',
        fontSize: 13,
        fontWeight: FontWeight.w800,
        color: ink,
      ),
    ),
    tabBarTheme: const TabBarThemeData(
      labelColor: ink,
      unselectedLabelColor: muted,
      indicatorColor: zapYellow,
      indicatorSize: TabBarIndicatorSize.label,
      dividerColor: line,
      labelStyle: TextStyle(
        fontFamily: 'packages/kraveo_ui/Jakarta',
        fontWeight: FontWeight.w800,
        fontSize: 13,
      ),
      unselectedLabelStyle: TextStyle(
        fontFamily: 'packages/kraveo_ui/Jakarta',
        fontWeight: FontWeight.w600,
        fontSize: 13,
      ),
    ),
    progressIndicatorTheme: const ProgressIndicatorThemeData(
      color: ink,
      linearTrackColor: zapYellowSoft,
    ),
    snackBarTheme: SnackBarThemeData(
      backgroundColor: ink,
      contentTextStyle: const TextStyle(color: Colors.white, fontSize: 14),
      behavior: SnackBarBehavior.floating,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
    ),
    dividerTheme: const DividerThemeData(color: line, thickness: 1, space: 1),
    dividerColor: line,
  );
}

class CustomerScope extends InheritedNotifier<CustomerSession> {
  const CustomerScope({
    super.key,
    required CustomerSession session,
    required super.child,
  }) : super(notifier: session);
  static CustomerSession of(BuildContext c) =>
      c.dependOnInheritedWidgetOfExactType<CustomerScope>()!.notifier!;
}

void push(BuildContext c, Widget page) =>
    Navigator.of(c).push(MaterialPageRoute(builder: (_) => page));
void notice(BuildContext c, String message) =>
    ScaffoldMessenger.of(c).showSnackBar(
      SnackBar(
        content: Text(message),
        behavior: SnackBarBehavior.floating,
        backgroundColor: ink,
        margin: const EdgeInsets.fromLTRB(16, 0, 16, 16),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      ),
    );

class ActionButton extends StatefulWidget {
  const ActionButton(
    this.text,
    this.action, {
    super.key,
    this.icon,
    this.tonal = false,
  });
  final String text;
  final Future<void> Function()? action;
  final IconData? icon;
  final bool tonal;
  @override
  State<ActionButton> createState() => _ActionButtonState();
}

class _ActionButtonState extends State<ActionButton> {
  bool busy = false;
  @override
  Widget build(BuildContext context) {
    final child = Row(
      mainAxisAlignment: MainAxisAlignment.center,
      mainAxisSize: MainAxisSize.min,
      children: [
        if (busy)
          SizedBox(
            width: 18,
            height: 18,
            child: CircularProgressIndicator(
              strokeWidth: 2,
              color: widget.tonal ? ink : Colors.white,
            ),
          )
        else if (widget.icon != null)
          Icon(widget.icon, size: 18),
        if (busy || widget.icon != null) const SizedBox(width: 10),
        Flexible(
          child: Text(busy ? 'Please wait…' : widget.text,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              textAlign: TextAlign.center),
        ),
      ],
    );
    Future<void> act() async {
      setState(() => busy = true);
      try {
        await widget.action!();
      } catch (e) {
        if (context.mounted) {
          notice(
            context,
            e is CustomerProblem
                ? e.message
                : e is FormatException
                    ? e.message
                    : 'Unable to complete this action. Please retry.',
          );
        }
      } finally {
        if (mounted) setState(() => busy = false);
      }
    }

    // Primary actions are navy; tonal (secondary / Add-style) actions are
    // bright yellow with navy text for contrast.
    return widget.tonal
        ? FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: zapYellow,
              foregroundColor: ink,
              disabledBackgroundColor: zapYellowSoft,
              disabledForegroundColor: muted,
            ),
            onPressed: busy || widget.action == null ? null : act,
            child: child,
          )
        : FilledButton(
            onPressed: busy || widget.action == null ? null : act,
            child: child,
          );
  }
}

class Panel extends StatelessWidget {
  const Panel({
    super.key,
    required this.child,
    this.color = Colors.white,
    this.padding = 16,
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
          side: const BorderSide(color: line),
        ),
        child: Padding(padding: EdgeInsets.all(padding), child: child),
      );
}

/// Yellow Add-style secondary button (quick-commerce product cards).
class AddButton extends StatelessWidget {
  const AddButton({super.key, this.label = 'Add To Cart', this.onPressed});
  final String label;
  final VoidCallback? onPressed;
  @override
  Widget build(BuildContext context) => FilledButton(
        style: FilledButton.styleFrom(
          backgroundColor: zapYellow,
          foregroundColor: ink,
          disabledBackgroundColor: zapYellowSoft,
          disabledForegroundColor: muted,
          minimumSize: const Size(84, 30),
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 5),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(4)),
          textStyle: const TextStyle(
            fontFamily: 'packages/kraveo_ui/Jakarta',
            fontSize: 11,
            fontWeight: FontWeight.w800,
            letterSpacing: .4,
          ),
        ),
        onPressed: onPressed,
        child: Text(label),
      );
}

/// Dark green quantity stepper pill: `−  qty  +`.
class QuantityStepperPill extends StatelessWidget {
  const QuantityStepperPill({
    super.key,
    required this.quantity,
    this.onIncrement,
    this.onDecrement,
    this.unitLabel,
  });
  final int quantity;
  final VoidCallback? onIncrement;
  final VoidCallback? onDecrement;
  final String? unitLabel;
  @override
  Widget build(BuildContext context) {
    Widget step(IconData icon, VoidCallback? action, String label) => Semantics(
          button: true,
          label: label,
          child: InkWell(
            onTap: action,
            borderRadius: BorderRadius.circular(999),
            child: SizedBox(
              width: 34,
              height: 36,
              child: Icon(
                icon,
                size: 18,
                color: action == null
                    ? Colors.white.withValues(alpha: .45)
                    : Colors.white,
              ),
            ),
          ),
        );
    return Material(
      color: stepperGreen,
      borderRadius: BorderRadius.circular(999),
      clipBehavior: Clip.antiAlias,
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          step(Icons.remove_rounded, onDecrement, 'Decrease quantity'),
          ConstrainedBox(
            constraints: const BoxConstraints(minWidth: 28),
            child: Text(
              unitLabel == null ? '$quantity' : '$quantity $unitLabel',
              textAlign: TextAlign.center,
              style: const TextStyle(
                color: Colors.white,
                fontSize: 14,
                fontWeight: FontWeight.w800,
              ),
            ),
          ),
          step(Icons.add_rounded, onIncrement, 'Increase quantity'),
        ],
      ),
    );
  }
}

/// White rounded search input, as used on the navy quick-commerce header.
class ZapSearchField extends StatelessWidget {
  const ZapSearchField({
    super.key,
    this.controller,
    this.hintText = 'Search materials…',
    this.onChanged,
    this.onSubmitted,
    this.onTap,
    this.readOnly = false,
    this.autofocus = false,
  });
  final TextEditingController? controller;
  final String hintText;
  final ValueChanged<String>? onChanged;
  final ValueChanged<String>? onSubmitted;
  final VoidCallback? onTap;
  final bool readOnly;
  final bool autofocus;
  @override
  Widget build(BuildContext context) => TextField(
        controller: controller,
        onChanged: onChanged,
        onSubmitted: onSubmitted,
        onTap: onTap,
        readOnly: readOnly,
        autofocus: autofocus,
        textInputAction: TextInputAction.search,
        style: const TextStyle(color: ink, fontSize: 14),
        decoration: InputDecoration(
          hintText: hintText,
          filled: true,
          fillColor: Colors.white,
          isDense: true,
          prefixIcon: const Icon(Icons.search_rounded, color: ink, size: 20),
          suffixIcon: const Icon(Icons.tune_rounded, color: ink, size: 20),
          contentPadding:
              const EdgeInsets.symmetric(horizontal: 16, vertical: 13),
          border: OutlineInputBorder(
            borderRadius: BorderRadius.circular(8),
            borderSide: BorderSide.none,
          ),
          enabledBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(8),
            borderSide: BorderSide.none,
          ),
          focusedBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(12),
            borderSide: const BorderSide(color: zapYellow, width: 2),
          ),
        ),
      );
}

class RequiredLabel extends StatelessWidget {
  const RequiredLabel(this.text, {super.key});
  final String text;

  @override
  Widget build(BuildContext context) => Text.rich(
        TextSpan(
          children: [
            TextSpan(text: text),
            TextSpan(
              text: ' *',
              style: TextStyle(
                color: Theme.of(context).colorScheme.error,
                fontWeight: FontWeight.w800,
              ),
            ),
          ],
        ),
        semanticsLabel: '$text, required',
      );
}

class Section extends StatelessWidget {
  const Section(
    this.title, {
    super.key,
    this.action,
    this.onTap,
    this.padding = const EdgeInsets.only(top: 20, bottom: 10),
  });
  final String title;
  final String? action;
  final VoidCallback? onTap;
  final EdgeInsetsGeometry padding;
  @override
  Widget build(BuildContext context) => Padding(
        padding: padding,
        child: Row(
          children: [
            Expanded(
              child: Text(title, style: Theme.of(context).textTheme.titleLarge),
            ),
            if (action != null)
              TextButton(onPressed: onTap, child: Text(action!)),
          ],
        ),
      );
}

class StatusPill extends StatelessWidget {
  const StatusPill(this.status, {super.key});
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
          ? green
          : const Color(0xFFB45309);
  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
        decoration: BoxDecoration(
          color: tone.withValues(alpha: .08),
          borderRadius: BorderRadius.circular(999),
        ),
        child: Text(
          label(status),
          style:
              TextStyle(color: tone, fontSize: 11, fontWeight: FontWeight.w700),
        ),
      );
}

class EmptyState extends StatelessWidget {
  const EmptyState(
    this.title,
    this.message, {
    super.key,
    this.icon = Icons.inventory_2_outlined,
    this.action,
  });
  final String title, message;
  final IconData icon;
  final Widget? action;
  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 38, horizontal: 20),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            CircleAvatar(
              radius: 34,
              backgroundColor: zapYellowSoft,
              child: Icon(icon, size: 30, color: ink),
            ),
            const SizedBox(height: 20),
            Text(
              title,
              textAlign: TextAlign.center,
              style: Theme.of(context).textTheme.titleLarge,
            ),
            const SizedBox(height: 9),
            Text(
              message,
              textAlign: TextAlign.center,
              style: const TextStyle(color: muted, height: 1.6),
            ),
            if (action != null) ...[const SizedBox(height: 22), action!],
          ],
        ),
      );
}

class RemotePage<T> extends StatefulWidget {
  const RemotePage({
    super.key,
    required this.load,
    required this.builder,
    this.title,
    this.beforeRefresh,
    this.pullToRefresh = true,
    this.retainDuringRefresh = false,
    this.refreshAlongside,
  });
  final VoidCallback? beforeRefresh;
  final bool pullToRefresh;
  final bool retainDuringRefresh;
  final Future<void> Function()? refreshAlongside;
  final Future<T> Function() load;
  final Widget Function(T, Future<void> Function()) builder;
  final String? title;
  @override
  State<RemotePage<T>> createState() => _RemotePageState<T>();
}

class _RemotePageState<T> extends State<RemotePage<T>> {
  late Future<T> future;
  Future<void>? _refresh;
  @override
  void initState() {
    super.initState();
    future = widget.load();
  }

  Future<void> reload() {
    if (_refresh != null) return _refresh!;
    final next = Future<T>.sync(widget.load);
    setState(() {
      future = next;
    });
    final completion = next.then<void>(
      (_) {},
      onError: (Object _, StackTrace __) {},
    );
    _refresh = completion;
    completion.whenComplete(() {
      if (identical(_refresh, completion)) _refresh = null;
    });
    return completion;
  }

  @override
  Widget build(BuildContext context) {
    final content = FutureBuilder<T>(
      future: future,
      builder: (c, s) {
        if (s.connectionState != ConnectionState.done &&
            !(widget.retainDuringRefresh && s.hasData)) {
          return const Center(child: CircularProgressIndicator());
        }
        if (s.hasError) {
          final problem =
              s.error is CustomerProblem ? s.error as CustomerProblem : null;
          final status = problem?.status;
          final heading = switch (status ?? 0) {
            401 => 'Sign in again',
            403 => 'Access unavailable',
            404 => widget.title == null
                ? 'This item is unavailable'
                : '${widget.title} unavailable',
            429 => 'Too many requests',
            >= 500 => 'Service temporarily unavailable',
            _ => 'Could not load ${widget.title?.toLowerCase() ?? 'this page'}',
          };
          return ListView(
            physics: const AlwaysScrollableScrollPhysics(),
            children: [
              EmptyState(
                heading,
                status == 404
                    ? 'The requested information is unavailable. Refresh to check again. If it still cannot be loaded, contact support.'
                    : problem?.message ?? 'Please try again.',
                icon: status == 401 || status == 403
                    ? Icons.lock_outline
                    : status == 404
                        ? Icons.info_outline
                        : Icons.cloud_off_outlined,
                action: ActionButton('Retry', reload),
              ),
            ],
          );
        }
        if (!s.hasData) return const Center(child: CircularProgressIndicator());
        final body = widget.builder(s.data as T, reload);
        if (!widget.pullToRefresh) return body;
        return RefreshIndicator(
          color: ink,
          backgroundColor: zapYellow,
          onRefresh: () async {
            widget.beforeRefresh?.call();
            await Future.wait<void>([
              reload(),
              if (widget.refreshAlongside != null) widget.refreshAlongside!(),
            ]);
          },
          child: body,
        );
      },
    );
    return widget.title == null
        ? content
        : Scaffold(
            appBar: AppBar(
              title: Text(widget.title!),
              actions: [
                IconButton(
                  onPressed: () {
                    widget.beforeRefresh?.call();
                    reload();
                  },
                  icon: const Icon(Icons.refresh),
                  tooltip: 'Refresh',
                ),
              ],
            ),
            body: SafeArea(
              child: Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 760),
                  child: content,
                ),
              ),
            ),
          );
  }
}

class SignedIn extends StatelessWidget {
  const SignedIn({super.key, required this.child});
  final Widget child;
  @override
  Widget build(BuildContext context) {
    final s = CustomerScope.of(context);
    return s.signedIn
        ? child
        : ListView(
            children: [
              EmptyState(
                'Your next project starts here',
                'Sign in to manage your cart, orders and delivery sites.',
                icon: Icons.person_outline_rounded,
                action: ActionButton(
                  'Sign in securely',
                  () async => push(context, const SplyzoReferenceAuthScreen()),
                  icon: Icons.arrow_forward,
                ),
              ),
              if (s.authNotice != null)
                Padding(
                  padding: const EdgeInsets.all(20),
                  child: Text(s.authNotice!, textAlign: TextAlign.center),
                ),
            ],
          );
  }
}

class AmountRow extends StatelessWidget {
  const AmountRow(this.title, this.amount, {super.key, this.total = false});
  final String title;
  final Object? amount;
  final bool total;
  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 7),
        child: Row(
          children: [
            Expanded(
              child: Text(
                title,
                style: TextStyle(
                  color: total ? ink : muted,
                  fontWeight: total ? FontWeight.w800 : FontWeight.w400,
                ),
              ),
            ),
            Text(
              money(amount),
              style: TextStyle(
                fontSize: total ? 22 : 14,
                fontWeight: FontWeight.w700,
              ),
            ),
          ],
        ),
      );
}

Widget totals(Data d) => Column(
      children: [
        AmountRow('Materials', d['subtotalPaise']),
        if ('${d['discountPaise'] ?? 0}' != '0')
          AmountRow('Discount', d['discountPaise']),
        AmountRow('Tax', d['taxPaise']),
        AmountRow('Delivery', d['deliveryPaise']),
        const Divider(),
        AmountRow('Total', d['totalPaise'], total: true),
      ],
    );
