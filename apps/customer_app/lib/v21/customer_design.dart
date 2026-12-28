import 'dart:async';

import 'package:flutter/material.dart';
import 'package:splyzo_ui/splyzo_ui.dart';

import 'customer_api.dart';
import 'customer_session.dart';
import 'customer_reference_auth.dart';

const ink = SplyzoColors.textDark,
    accent = SplyzoColors.orangeDark,
    paper = Colors.white,
    muted = SplyzoColors.textGrey,
    line = SplyzoColors.border,
    green = SplyzoColors.primaryText;
ThemeData customerTheme() {
  final scheme = ColorScheme.fromSeed(
    seedColor: SplyzoColors.primary,
    primary: ink,
    secondary: accent,
    surface: Colors.white,
  );
  return ThemeData(
    useMaterial3: true,
    colorScheme: scheme,
    scaffoldBackgroundColor: paper,
    fontFamily: 'packages/kraveo_ui/Jakarta',
    textTheme: const TextTheme(
      headlineLarge: TextStyle(
        fontFamily: 'packages/kraveo_ui/Bricolage',
        fontSize: 34,
        fontWeight: FontWeight.w700,
        height: 1.13,
        color: ink,
      ),
      headlineSmall: TextStyle(
        fontFamily: 'packages/kraveo_ui/Bricolage',
        fontSize: 25,
        fontWeight: FontWeight.w700,
        color: ink,
      ),
      titleLarge: TextStyle(
        fontSize: 20,
        fontWeight: FontWeight.w700,
        color: ink,
      ),
      titleMedium: TextStyle(
        fontSize: 15,
        fontWeight: FontWeight.w700,
        color: ink,
      ),
      bodyMedium: TextStyle(fontSize: 14, height: 1.5, color: ink),
      bodySmall: TextStyle(fontSize: 12, height: 1.5, color: muted),
    ),
    appBarTheme: const AppBarTheme(
      backgroundColor: paper,
      foregroundColor: ink,
      surfaceTintColor: Colors.transparent,
      centerTitle: false,
    ),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: SplyzoColors.mintSoft,
      contentPadding: const EdgeInsets.all(17),
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(16),
        borderSide: const BorderSide(color: line),
      ),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(16),
        borderSide: const BorderSide(color: line),
      ),
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        backgroundColor: accent,
        foregroundColor: Colors.white,
        minimumSize: const Size(48, 52),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(15)),
        textStyle: const TextStyle(
          fontWeight: FontWeight.w700,
          fontSize: 14,
          fontFamily: 'packages/kraveo_ui/Jakarta',
        ),
      ),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(
        minimumSize: const Size(48, 48),
        side: const BorderSide(color: line),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(15)),
      ),
    ),
    navigationBarTheme: NavigationBarThemeData(
      backgroundColor: Colors.white,
      indicatorColor: accent.withValues(alpha: .13),
      labelTextStyle: WidgetStateProperty.all(
        const TextStyle(fontSize: 11, fontWeight: FontWeight.w600),
      ),
    ),
    chipTheme: ChipThemeData(
      selectedColor: accent.withValues(alpha: .13),
      backgroundColor: Colors.white,
      side: const BorderSide(color: line),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      labelStyle: const TextStyle(
        fontFamily: 'packages/kraveo_ui/Jakarta',
        color: ink,
      ),
    ),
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
      SnackBar(content: Text(message), behavior: SnackBarBehavior.floating),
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
          const SizedBox(
            width: 18,
            height: 18,
            child: CircularProgressIndicator(strokeWidth: 2),
          )
        else if (widget.icon != null)
          Icon(widget.icon, size: 18),
        if (busy || widget.icon != null) const SizedBox(width: 10),
        Flexible(child: Text(busy ? 'Please wait…' : widget.text)),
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

    return widget.tonal
        ? OutlinedButton(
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
    this.padding = 20,
  });
  final Widget child;
  final Color color;
  final double padding;
  @override
  Widget build(BuildContext context) => Material(
        color: color,
        clipBehavior: Clip.antiAlias,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(22),
          side: const BorderSide(color: line),
        ),
        child: Padding(padding: EdgeInsets.all(padding), child: child),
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
    this.padding = const EdgeInsets.only(top: 26, bottom: 14),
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
      ? SplyzoColors.danger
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
          : SplyzoColors.primaryDark;
  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
        decoration: BoxDecoration(
          color: tone.withValues(alpha: .08),
          borderRadius: BorderRadius.circular(8),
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
              backgroundColor: accent.withValues(alpha: .1),
              child: Icon(icon, size: 30, color: accent),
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
    final completion =
        next.then<void>((_) {}, onError: (Object _, StackTrace __) {});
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

/// Quote countdown chip. Restarts cleanly when [deadline] changes (a fresh
/// quote after expiry) and localises its units; digits stay Latin.
class CustomerCountdown extends StatefulWidget {
  const CustomerCountdown({
    super.key,
    required this.deadline,
    required this.label,
    this.onExpired,
  });
  final DateTime deadline;
  final String label;
  final VoidCallback? onExpired;
  @override
  State<CustomerCountdown> createState() => _CustomerCountdownState();
}

class _CustomerCountdownState extends State<CustomerCountdown> {
  Timer? _timer;
  bool _expiredNotified = false;

  void _start() {
    _timer?.cancel();
    _expiredNotified = false;
    _timer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (!mounted) return;
      setState(() {});
      if (!_expiredNotified && !widget.deadline.isAfter(DateTime.now())) {
        _expiredNotified = true;
        _timer?.cancel();
        widget.onExpired?.call();
      }
    });
  }

  @override
  void initState() {
    super.initState();
    _start();
  }

  @override
  void didUpdateWidget(CustomerCountdown old) {
    super.didUpdateWidget(old);
    // New deadline (re-checked price): restart ticking even if the old
    // countdown had already expired and cancelled its timer.
    if (old.deadline != widget.deadline) _start();
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  String _durationText(BuildContext context, Duration left) {
    final language = SplyzoLanguageScope.languageOf(context);
    final (hour, minute, second) = switch (language) {
      SplyzoLanguage.hindi => ('घंटा', 'मिनट', 'सेकंड'),
      SplyzoLanguage.hinglish => ('ghanta', 'minute', 'second'),
      SplyzoLanguage.english => ('hr', 'min', 'sec'),
    };
    if (left.inMinutes < 1) return '${left.inSeconds} $second';
    if (left.inMinutes < 60) return '${left.inMinutes} $minute';
    final minutes = left.inMinutes % 60;
    return minutes == 0
        ? '${left.inHours} $hour'
        : '${left.inHours} $hour $minutes $minute';
  }

  @override
  Widget build(BuildContext context) {
    final strings = SplyzoLanguageScope.of(context);
    final left = widget.deadline.difference(DateTime.now());
    final over = left.isNegative || left == Duration.zero;
    final urgent = !over && left.inMinutes < 15;
    final text = over
        ? strings.timeOver
        : '${widget.label}: ${_durationText(context, left)}';
    return Semantics(
      label: text,
      child: ExcludeSemantics(
        child: Container(
          key: const Key('customer-countdown'),
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
          decoration: BoxDecoration(
            color: over || urgent
                ? SplyzoColors.dangerTint
                : SplyzoColors.warningTint,
            borderRadius: BorderRadius.circular(20),
            border: Border.all(
                color: over || urgent
                    ? SplyzoColors.danger
                    : SplyzoColors.warning),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(Icons.timer_outlined,
                  size: 16,
                  color: over || urgent
                      ? SplyzoColors.danger
                      : SplyzoColors.warning),
              const SizedBox(width: 5),
              Flexible(
                child: Text(text,
                    style: TextStyle(
                        color: over || urgent
                            ? SplyzoColors.danger
                            : SplyzoColors.warning,
                        fontWeight: FontWeight.w700,
                        fontSize: 12)),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
