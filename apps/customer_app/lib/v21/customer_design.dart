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
    fontFamilyFallback: const ['packages/kraveo_ui/NotoDevanagari'],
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
    final strings = SplyzoLanguageScope.of(context);
    // Busy keeps the real label (never swaps to a generic "Please wait"):
    // the user must still know which action is running.
    final child = Row(
      mainAxisAlignment: MainAxisAlignment.center,
      mainAxisSize: MainAxisSize.min,
      children: [
        if (busy)
          // Determinate (static) arc: an indeterminate spinner keeps
          // animating behind confirmation dialogs, so the screen never
          // settles and reduced-motion users get constant motion.
          const SizedBox(
            width: 18,
            height: 18,
            child: CircularProgressIndicator(strokeWidth: 2, value: 0.7),
          )
        else if (widget.icon != null)
          Icon(widget.icon, size: 18),
        if (busy || widget.icon != null) const SizedBox(width: 10),
        Flexible(child: Text(widget.text)),
      ],
    );
    Future<void> act() async {
      if (busy || widget.action == null) return;
      setState(() => busy = true);
      try {
        await widget.action!();
      } catch (e) {
        if (context.mounted) {
          notice(
            context,
            e is CustomerProblem
                ? e.localizedMessage(context.splyzo)
                : e is FormatException
                    ? e.message
                    : context.splyzo.unableToCompleteThisActionPleaseRetry,
          );
        }
      } finally {
        if (mounted) setState(() => busy = false);
      }
    }

    final enabled = !busy && widget.action != null;
    final button = widget.tonal
        ? OutlinedButton(onPressed: enabled ? act : null, child: child)
        : FilledButton(onPressed: enabled ? act : null, child: child);
    return Semantics(
      button: true,
      enabled: enabled,
      liveRegion: busy,
      label: busy ? '${widget.text}, ${strings.loading}' : widget.text,
      onTap: enabled ? act : null,
      child: ExcludeSemantics(child: button),
    );
  }
}

/// Disclosure for a capped list: more items exist beyond what is shown
/// and there is no cursor to reach them. Render whenever a page is
/// truncated with a null nextCursor (or a cursor repeats).
class MoreItemsDisclosure extends StatelessWidget {
  const MoreItemsDisclosure({super.key, this.show = true});
  final bool show;
  @override
  Widget build(BuildContext context) => show
      ? Padding(
          padding: const EdgeInsets.only(top: 12, bottom: 4),
          child: Text(
            SplyzoLanguageScope.of(context).moreListItemsExist,
            key: const Key('more-items-disclosure'),
            style: const TextStyle(color: muted, fontSize: 12),
          ),
        )
      : const SizedBox.shrink();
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
        semanticsLabel: SplyzoLanguageScope.of(context).requiredLine(text),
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

/// Adapter over the canonical [SplyzoStatusChip]: localised label and
/// tone from the shared status map; unknown codes stay neutral.
class StatusPill extends StatelessWidget {
  const StatusPill(this.status, {super.key});
  final String status;
  @override
  Widget build(BuildContext context) => SplyzoStatusChip(
        label: SplyzoLanguageScope.of(context).statusLabel(status),
        tone: splyzoStatusTone(status),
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
    this.embedded = false,
    this.embeddedTitle,
  });
  final VoidCallback? beforeRefresh;
  final bool pullToRefresh;
  final bool retainDuringRefresh;
  final Future<void> Function()? refreshAlongside;
  final Future<T> Function() load;
  final Widget Function(T, Future<void> Function()) builder;
  final String? title;

  /// Embedded in a larger scroll view as one section: loading and
  /// error render inline (never a nested scroll view, never blanking
  /// sibling sections), and [embeddedTitle] names the section in the
  /// error heading without turning this into a full page.
  final bool embedded;
  final String? embeddedTitle;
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
          return widget.embedded
              ? const Padding(
                  padding: EdgeInsets.symmetric(vertical: 28),
                  child: Center(child: CircularProgressIndicator()),
                )
              : const Center(child: CircularProgressIndicator());
        }
        if (s.hasError) {
          final problem =
              s.error is CustomerProblem ? s.error as CustomerProblem : null;
          final status = problem?.status;
          final strings = context.splyzo;
          final heading = switch (status ?? 0) {
            401 => strings.signInAgain,
            403 => strings.accessUnavailable,
            404 => (widget.title ?? widget.embeddedTitle) == null
                ? strings.thisItemIsUnavailable
                : strings
                    .unavailableLine((widget.title ?? widget.embeddedTitle)!),
            429 => strings.tooManyRequests,
            >= 500 => strings.serviceTemporarilyUnavailable,
            _ => SplyzoLanguageScope.of(context).couldLoadLine(
                (widget.title ?? widget.embeddedTitle)?.toLowerCase() ??
                    SplyzoLanguageScope.of(context).page,
              ),
          };
          final errorState = EmptyState(
            heading,
            status == 404
                ? strings.requestedInformationIsUnavailableRefreshToCheck
                : problem?.localizedMessage(strings) ?? strings.pleaseTryAgain,
            icon: status == 401 || status == 403
                ? Icons.lock_outline
                : status == 404
                    ? Icons.info_outline
                    : Icons.cloud_off_outlined,
            action: ActionButton(strings.retry, reload),
          );
          if (widget.embedded) return errorState;
          return ListView(
            physics: const AlwaysScrollableScrollPhysics(),
            children: [errorState],
          );
        }
        if (!s.hasData) return const Center(child: CircularProgressIndicator());
        final body = widget.builder(s.data as T, reload);
        if (!widget.pullToRefresh || widget.embedded) return body;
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
                  tooltip: SplyzoLanguageScope.of(context).refresh,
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
                SplyzoLanguageScope.of(context).nextProjectStartsHere,
                SplyzoLanguageScope.of(
                  context,
                ).signManageCartOrdersDeliverySites,
                icon: Icons.person_outline_rounded,
                action: ActionButton(
                  SplyzoLanguageScope.of(context).signSecurely,
                  () async => push(context, const SplyzoReferenceAuthScreen()),
                  icon: Icons.arrow_forward,
                ),
              ),
              if (s.authProblem != null || s.authNotice != null)
                Padding(
                  padding: const EdgeInsets.all(20),
                  child: Text(
                    s.authProblem?.localizedMessage(context.splyzo) ??
                        s.authNotice!.localized(context.splyzo),
                    textAlign: TextAlign.center,
                  ),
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

Widget totals(BuildContext context, Data d) => Column(
      children: [
        AmountRow(
            SplyzoLanguageScope.of(context).materials, d['subtotalPaise']),
        if ('${d['discountPaise'] ?? 0}' != '0')
          AmountRow(
              SplyzoLanguageScope.of(context).discount, d['discountPaise']),
        AmountRow(SplyzoLanguageScope.of(context).tax, d['taxPaise']),
        AmountRow(SplyzoLanguageScope.of(context).delivery, d['deliveryPaise']),
        const Divider(),
        AmountRow(
          SplyzoLanguageScope.of(context).total,
          d['totalPaise'],
          total: true,
        ),
      ],
    );

/// Quote countdown chip: adapter over the canonical [SplyzoCountdown]
/// (restart on deadline change, localised units, live-region expiry).
class CustomerCountdown extends StatelessWidget {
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
  Widget build(BuildContext context) => SplyzoCountdown(
        deadline: deadline,
        label: label,
        onExpired: onExpired,
        chipKey: const Key('customer-countdown'),
      );
}

/// Cursor-paged list with load-more: dedupes by id, refuses a repeated
/// cursor (server bug must not loop forever), keeps loaded items on a
/// load-more failure and offers retry. Key it by account epoch at the
/// call site so another user's items never linger.
class CustomerPagedList extends StatefulWidget {
  const CustomerPagedList({
    super.key,
    required this.loadPage,
    required this.itemBuilder,
    this.header,
    this.empty,
    this.padding = const EdgeInsets.all(22),
  });
  final Future<CustomerPage> Function(String? cursor) loadPage;
  final Widget Function(Data item) itemBuilder;
  final Widget? header;
  final Widget? empty;
  final EdgeInsetsGeometry padding;
  @override
  State<CustomerPagedList> createState() => _CustomerPagedListState();
}

class _CustomerPagedListState extends State<CustomerPagedList> {
  final items = <Data>[];
  final _seenCursors = <String>{};
  String? _cursor;
  bool _loading = true;
  bool _loadingMore = false;
  String? _error;
  bool _moreError = false;
  bool _truncated = false;
  int _generation = 0;

  @override
  void initState() {
    super.initState();
    _load(first: true, initial: true);
  }

  Future<void> _load({bool first = false, bool initial = false}) async {
    if (_loadingMore) return;
    final generation = ++_generation;
    final requested = first ? null : _cursor;
    if (!first && requested == null) return;
    if (!initial) {
      setState(() {
        if (first) {
          _loading = true;
          _error = null;
        } else {
          _loadingMore = true;
          _moreError = false;
        }
      });
    }
    try {
      final result = await widget.loadPage(requested);
      if (!mounted || generation != _generation) return;
      setState(() {
        if (first) {
          items.clear();
          _seenCursors.clear();
        }
        for (final item in result.items) {
          if (!items.any((x) => x['id'] != null && x['id'] == item['id'])) {
            items.add(item);
          }
        }
        _truncated = result.truncated;
        final next = result.nextCursor;
        if (next != null && (next == requested || !_seenCursors.add(next))) {
          // Repeated cursor: stop instead of fetching the same page forever.
          _cursor = null;
          _moreError = true;
        } else {
          _cursor = next;
        }
        _loading = false;
        _loadingMore = false;
      });
    } catch (e) {
      if (!mounted || generation != _generation) return;
      setState(() {
        _loading = false;
        _loadingMore = false;
        if (first && items.isEmpty) {
          _error = e is CustomerProblem
              ? e.localizedMessage(context.splyzo)
              : context.splyzo.couldNotLoadPleaseTryAgain;
        } else {
          _moreError = true;
        }
      });
    }
  }

  Future<void> _refresh() async {
    _cursor = null;
    await _load(first: true);
  }

  @override
  Widget build(BuildContext context) {
    final strings = SplyzoLanguageScope.of(context);
    if (_loading && items.isEmpty) {
      return const Center(child: CircularProgressIndicator());
    }
    return RefreshIndicator(
      onRefresh: _refresh,
      child: ListView(
        padding: widget.padding,
        physics: const AlwaysScrollableScrollPhysics(),
        children: [
          if (widget.header != null) widget.header!,
          if (_error != null)
            EmptyState(
              strings.couldNotOpen,
              _error!,
              icon: Icons.cloud_off_outlined,
              action: ActionButton(strings.retry, () => _load(first: true)),
            )
          else if (items.isEmpty && widget.empty != null)
            widget.empty!,
          for (final item in items) widget.itemBuilder(item),
          if (_moreError)
            Padding(
              padding: const EdgeInsets.only(top: 12),
              child: ActionButton(
                strings.retry,
                _cursor == null ? _refresh : () => _load(),
                tonal: true,
              ),
            )
          else if (_cursor != null)
            Padding(
              padding: const EdgeInsets.only(top: 12),
              child: OutlinedButton(
                key: const Key('customer-load-more'),
                onPressed: _loadingMore ? null : () => _load(),
                child: Text(_loadingMore ? strings.loading : strings.loadMore),
              ),
            )
          else if (_truncated)
            const MoreItemsDisclosure(),
        ],
      ),
    );
  }
}
