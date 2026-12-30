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
  return Uri.https(
    'wa.me',
    '/${phone.substring(1)}',
    message == null || message.isEmpty ? null : {'text': message},
  );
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
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(strings.couldNotOpen)));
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
/// so a low-literacy user can match them with the clock. Units localise
/// through [strings]; the no-strings form keeps English units.
String splyzoDurationText(Duration left, [SplyzoStrings? strings]) {
  final s = strings ?? const SplyzoStrings(SplyzoLanguage.english);
  if (left.isNegative || left == Duration.zero) return '0 ${s.minuteUnit}';
  if (left.inMinutes < 1) return '${left.inSeconds} ${s.secondUnit}';
  if (left.inMinutes < 60) return '${left.inMinutes} ${s.minuteUnit}';
  final hours = left.inHours;
  final minutes = left.inMinutes % 60;
  return minutes == 0
      ? '$hours ${s.hourUnit}'
      : '$hours ${s.hourUnit} $minutes ${s.minuteUnit}';
}

String splyzoCountdownText(
  DateTime deadline,
  SplyzoStrings strings,
  DateTime now,
) {
  final left = deadline.difference(now);
  if (left.isNegative || left == Duration.zero) return strings.timeOver;
  return splyzoDurationText(left, strings);
}

/// Live countdown chip. [label] is the simple prefix, e.g. acceptTimeLeft;
/// empty label falls back to the localised "Time left". Restarts ticking
/// when [deadline] changes (even after expiry cancelled the timer), calls
/// [onExpired] once per deadline, and announces expiry / under-15-minutes
/// through a live region (not every second).
class SplyzoCountdown extends StatefulWidget {
  const SplyzoCountdown({
    super.key,
    required this.deadline,
    required this.label,
    this.onExpired,
    this.now,
    this.chipKey,
  });

  final DateTime deadline;
  final String label;
  final VoidCallback? onExpired;

  /// Test clock override.
  final DateTime Function()? now;

  /// Key for the visible chip (adapters keep their historic key).
  final Key? chipKey;

  @override
  State<SplyzoCountdown> createState() => _SplyzoCountdownState();
}

class _SplyzoCountdownState extends State<SplyzoCountdown> {
  Timer? _timer;
  bool _expiredNotified = false;
  bool _urgentAnnounced = false;

  DateTime get _now => widget.now?.call() ?? DateTime.now();

  void _start() {
    _timer?.cancel();
    _expiredNotified = false;
    _urgentAnnounced = false;
    _timer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (!mounted) return;
      setState(() {});
      final left = widget.deadline.difference(_now);
      if (!left.isNegative && left > Duration.zero && left.inMinutes < 15) {
        _urgentAnnounced = true;
      }
      if (!_expiredNotified && !widget.deadline.isAfter(_now)) {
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
  void didUpdateWidget(SplyzoCountdown old) {
    super.didUpdateWidget(old);
    if (old.deadline != widget.deadline) _start();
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
    final prefix = widget.label.isEmpty ? strings.timeLeft : widget.label;
    final text = over
        ? strings.timeOver
        : '$prefix: ${splyzoDurationText(left, strings)}';
    // Announce only the two moments that matter; a live region that
    // changes every second would talk over the user.
    final announce = over || urgent || _urgentAnnounced;
    return Semantics(
      label: text,
      liveRegion: announce,
      child: ExcludeSemantics(
        child: Container(
          key: widget.chipKey ?? const Key('splyzo-countdown'),
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
          decoration: BoxDecoration(
            color: over || urgent
                ? SplyzoColors.dangerTint
                : SplyzoColors.warningTint,
            borderRadius: BorderRadius.circular(20),
            border: Border.all(
              color:
                  over || urgent ? SplyzoColors.danger : SplyzoColors.warning,
            ),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                Icons.timer_outlined,
                size: 16,
                color:
                    over || urgent ? SplyzoColors.danger : SplyzoColors.warning,
              ),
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
  return '${ist.day} ${strings.monthShort(ist.month)}';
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
