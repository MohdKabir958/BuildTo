import 'dart:async';

import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import 'splyzo_language.dart';
import 'splyzo_theme.dart';

/// Batch 5 shared helpers: human time, countdown, call/WhatsApp.
/// No demo numbers: callers pass only server/admin-configured numbers.

/// Returns a dialable E.164-ish number or null. Never invents a country code:
/// a bare 10-digit number stays bare for tel:, and WhatsApp needs full
/// international digits, so it returns null for bare numbers there.
String? splyzoCleanPhone(String? raw) {
  if (raw == null) return null;
  final trimmed = raw.trim();
  if (trimmed.isEmpty) return null;
  final plus = trimmed.startsWith('+');
  final digits = trimmed.replaceAll(RegExp(r'\D'), '');
  if (digits.length < 10 || digits.length > 15) return null;
  if (plus && digits.startsWith('0')) return null;
  return plus ? '+$digits' : digits;
}

Uri? splyzoPhoneUri(String? raw) {
  final phone = splyzoCleanPhone(raw);
  return phone == null ? null : Uri(scheme: 'tel', path: phone);
}

Uri? splyzoWhatsAppUri(String? raw, {String? message}) {
  final phone = splyzoCleanPhone(raw);
  if (phone == null || !phone.startsWith('+')) return null;
  return Uri.https('wa.me', '/${phone.substring(1)}',
      message == null || message.isEmpty ? null : {'text': message});
}

typedef SplyzoUriLauncher = Future<bool> Function(Uri uri);

Future<bool> splyzoLaunchUri(Uri uri) =>
    launchUrl(uri, mode: LaunchMode.externalApplication);

/// Call / WhatsApp buttons. Renders nothing when no real number is known,
/// so a missing admin/support number never shows a dead button.
class SplyzoContactActions extends StatelessWidget {
  const SplyzoContactActions({
    super.key,
    this.phone,
    this.whatsapp,
    this.whatsappMessage,
    this.launcher = splyzoLaunchUri,
    this.compact = false,
  });

  final String? phone;
  final String? whatsapp;
  final String? whatsappMessage;
  final SplyzoUriLauncher launcher;
  final bool compact;

  Future<void> _open(BuildContext context, Uri? uri) async {
    final strings = SplyzoLanguageScope.of(context);
    var ok = false;
    if (uri != null) {
      try {
        ok = await launcher(uri);
      } catch (_) {
        ok = false;
      }
    }
    if (!ok && context.mounted) {
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(strings.couldNotOpen)));
    }
  }

  @override
  Widget build(BuildContext context) {
    final strings = SplyzoLanguageScope.of(context);
    final tel = splyzoPhoneUri(phone);
    final wa = splyzoWhatsAppUri(whatsapp ?? phone, message: whatsappMessage);
    if (tel == null && wa == null) return const SizedBox.shrink();
    final style = OutlinedButton.styleFrom(
      minimumSize: Size(compact ? 0 : 120, SplyzoSpace.minTapTarget),
      foregroundColor: SplyzoColors.primaryText,
      side: const BorderSide(color: SplyzoColors.border),
    );
    return Wrap(
      spacing: 8,
      runSpacing: 8,
      children: [
        if (tel != null)
          Semantics(
            button: true,
            label: '${strings.callNow} ${splyzoCleanPhone(phone)}',
            child: OutlinedButton.icon(
              key: const Key('splyzo-call'),
              style: style,
              onPressed: () => _open(context, tel),
              icon: const Icon(Icons.call_rounded, size: 19),
              label: Text(strings.callNow),
            ),
          ),
        if (wa != null)
          Semantics(
            button: true,
            label: strings.whatsApp,
            child: OutlinedButton.icon(
              key: const Key('splyzo-whatsapp'),
              style: style,
              onPressed: () => _open(context, wa),
              icon: const Icon(Icons.chat_rounded, size: 19),
              label: Text(strings.whatsApp),
            ),
          ),
      ],
    );
  }
}

/// "2 hr 5 min" / "45 min" / "30 sec" — digits stay Latin in every language
/// so a low-literacy user can match them with the clock.
String splyzoDurationText(Duration left) {
  if (left.isNegative || left == Duration.zero) return '0 min';
  if (left.inMinutes < 1) return '${left.inSeconds} sec';
  if (left.inMinutes < 60) return '${left.inMinutes} min';
  final hours = left.inHours;
  final minutes = left.inMinutes % 60;
  return minutes == 0 ? '$hours hr' : '$hours hr $minutes min';
}

String splyzoCountdownText(
    DateTime deadline, SplyzoStrings strings, DateTime now) {
  final left = deadline.difference(now);
  if (left.isNegative || left == Duration.zero) return strings.timeOver;
  return splyzoDurationText(left);
}

/// Live countdown chip. [label] is the simple prefix, e.g. acceptTimeLeft.
/// Stops ticking once the deadline passes; calls [onExpired] once.
class SplyzoCountdown extends StatefulWidget {
  const SplyzoCountdown({
    super.key,
    required this.deadline,
    required this.label,
    this.onExpired,
    this.now,
  });

  final DateTime deadline;
  final String label;
  final VoidCallback? onExpired;

  /// Test clock override.
  final DateTime Function()? now;

  @override
  State<SplyzoCountdown> createState() => _SplyzoCountdownState();
}

class _SplyzoCountdownState extends State<SplyzoCountdown> {
  Timer? _timer;
  bool _expiredNotified = false;

  DateTime get _now => widget.now?.call() ?? DateTime.now();

  @override
  void initState() {
    super.initState();
    _timer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (!mounted) return;
      setState(() {});
      if (!_expiredNotified && !widget.deadline.isAfter(_now)) {
        _expiredNotified = true;
        _timer?.cancel();
        widget.onExpired?.call();
      }
    });
  }

  @override
  void didUpdateWidget(SplyzoCountdown old) {
    super.didUpdateWidget(old);
    if (old.deadline != widget.deadline) _expiredNotified = false;
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final strings = SplyzoLanguageScope.of(context);
    final left = widget.deadline.difference(_now);
    final over = left.isNegative || left == Duration.zero;
    final urgent = !over && left.inMinutes < 15;
    final text = over
        ? strings.timeOver
        : '${widget.label}: ${splyzoDurationText(left)}';
    return Semantics(
      label: text,
      child: ExcludeSemantics(
        child: Container(
          key: const Key('splyzo-countdown'),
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
                child: Text(
                  text,
                  style: TextStyle(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w800,
                    color: over || urgent
                        ? SplyzoColors.danger
                        : SplyzoColors.warning,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

const _months = [
  'Jan',
  'Feb',
  'Mar',
  'Apr',
  'May',
  'Jun',
  'Jul',
  'Aug',
  'Sep',
  'Oct',
  'Nov',
  'Dec',
];

String _istTime(DateTime ist) {
  final hour24 = ist.hour;
  final suffix = hour24 < 12 ? 'AM' : 'PM';
  var hour = hour24 % 12;
  if (hour == 0) hour = 12;
  final minute = ist.minute.toString().padLeft(2, '0');
  return '$hour:$minute $suffix';
}

String _istDay(DateTime ist, DateTime nowIst, SplyzoStrings strings) {
  final day = DateTime(ist.year, ist.month, ist.day);
  final today = DateTime(nowIst.year, nowIst.month, nowIst.day);
  final diff = day.difference(today).inDays;
  if (diff == 0) return strings.today;
  if (diff == 1) return strings.tomorrow;
  return '${ist.day} ${_months[ist.month - 1]}';
}

/// Human delivery window in IST: "Tomorrow, 10:00 AM – 12:00 PM".
/// Returns null when either end is missing/invalid — caller shows the
/// waiting text instead of a fake time.
String? splyzoHumanDeliveryWindow(
  DateTime? from,
  DateTime? until,
  SplyzoStrings strings, {
  DateTime? now,
}) {
  if (from == null || until == null || !until.isAfter(from)) return null;
  const istOffset = Duration(hours: 5, minutes: 30);
  final fromIst = from.toUtc().add(istOffset);
  final untilIst = until.toUtc().add(istOffset);
  final nowIst = (now ?? DateTime.now()).toUtc().add(istOffset);
  final sameDay = fromIst.year == untilIst.year &&
      fromIst.month == untilIst.month &&
      fromIst.day == untilIst.day;
  if (sameDay) {
    return '${_istDay(fromIst, nowIst, strings)}, '
        '${_istTime(fromIst)} – ${_istTime(untilIst)}';
  }
  return '${_istDay(fromIst, nowIst, strings)}, ${_istTime(fromIst)} – '
      '${_istDay(untilIst, nowIst, strings)}, ${_istTime(untilIst)}';
}
