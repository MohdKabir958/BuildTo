import 'package:flutter/material.dart';
import 'package:splyzo_ui/splyzo_ui.dart';

typedef SupportCall = Future<Map<String, dynamic>> Function(
  String method,
  String path, [
  Map<String, dynamic>? data,
]);

/// Valid next-page cursor from a server page, or null when paging is
/// done. A present-but-invalid cursor throws so the UI discloses the
/// failure instead of silently pretending the list is complete.
String? _nextCursor(Object? raw) {
  if (raw == null) return null;
  if (raw is String && raw.isNotEmpty) return raw;
  throw const FormatException('invalid cursor');
}

/// Rows of a server page; throws on a malformed page.
List<dynamic> _rows(Object? raw) {
  if (raw is List) return raw;
  throw const FormatException('invalid page');
}

/// Append [incoming] to [existing], dropping rows whose id is already
/// present (repeated pages must not duplicate rows).
List<dynamic> _appendUnique(List<dynamic> existing, List<dynamic> incoming) {
  final seen = <Object?>{
    for (final row in existing)
      if (row is Map && row['id'] != null) row['id'],
  };
  return [
    ...existing,
    for (final row in incoming)
      if (row is! Map || row['id'] == null || seen.add(row['id'])) row,
  ];
}

class SupportCenter extends StatefulWidget {
  const SupportCenter({super.key, required this.call, this.orderId});
  final SupportCall call;
  final String? orderId;
  @override
  State<SupportCenter> createState() => _SupportCenterState();
}

class _SupportCenterState extends State<SupportCenter> {
  final message = TextEditingController();
  List<dynamic> cases = [];
  String topic = 'Order issue';
  String? cursor, error;
  bool busy = false;
  final _seenCursors = <String>{};
  int _generation = 0;
  @override
  void initState() {
    super.initState();
    load();
  }

  @override
  void dispose() {
    message.dispose();
    super.dispose();
  }

  Future<void> load({bool more = false}) async {
    final generation = ++_generation;
    if (!more) _seenCursors.clear();
    setState(() {
      busy = true;
      error = null;
    });
    try {
      final response = await widget.call(
        'GET',
        '/v1/support-cases?limit=30${more && cursor != null ? '&after=${Uri.encodeQueryComponent(cursor!)}' : ''}',
      );
      if (!mounted || generation != _generation) return;
      final rows = _rows(response['data']);
      final next = _nextCursor(response['nextCursor']);
      if (next != null && !_seenCursors.add(next)) {
        throw const FormatException('repeated cursor');
      }
      setState(() {
        cases = more ? _appendUnique(cases, rows) : _appendUnique([], rows);
        cursor = next;
      });
    } catch (e) {
      if (mounted && generation == _generation) {
        setState(() {
          error = SplyzoLanguageScope.stringsOf(context).couldNotOpen;
          if (more) cursor = null;
        });
      }
    }
    if (mounted && generation == _generation) {
      setState(() => busy = false);
    }
  }

  Future<void> send() async {
    if (busy) return;
    if (message.text.trim().isEmpty) {
      setState(
        () => error = SplyzoLanguageScope.of(context).describeWhatNeedHelp,
      );
      return;
    }
    setState(() {
      busy = true;
      error = null;
    });
    try {
      await widget.call('POST', '/v1/support-cases', {
        'subject': topic,
        'description': message.text.trim(),
        if (widget.orderId != null) 'orderId': widget.orderId,
      });
      if (!mounted) return;
      message.clear();
      await load();
    } catch (e) {
      if (mounted)
        setState(() {
          error = SplyzoLanguageScope.of(context).couldNotOpen;
          busy = false;
        });
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(
          title: Text(SplyzoLanguageScope.of(context).helpRequests),
        ),
        body: RefreshIndicator(
          onRefresh: load,
          child: ListView(
            padding: const EdgeInsets.all(20),
            children: [
              Text(
                widget.orderId == null
                    ? SplyzoLanguageScope.of(context).sendRequestSupportTeam
                    : SplyzoLanguageScope.of(context).helpOrderLine(
                        widget.orderId!.substring(
                          0,
                          widget.orderId!.length.clamp(0, 8),
                        ),
                      ),
              ),
              const SizedBox(height: 12),
              DropdownButtonFormField<String>(
                isExpanded: true,
                initialValue: topic,
                items: [
                  for (final t in [
                    'Order issue',
                    'Refund request',
                    'Missing or damaged items',
                    'Delivery issue',
                    'Account help',
                  ])
                    DropdownMenuItem(
                      value: t,
                      child: Text(
                        SplyzoLanguageScope.of(context).supportTopicLabel(t),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                ],
                onChanged: busy ? null : (v) => setState(() => topic = v!),
                decoration: InputDecoration(
                  labelText: SplyzoLanguageScope.of(context).whatNeedHelp,
                ),
              ),
              TextField(
                controller: message,
                enabled: !busy,
                minLines: 3,
                maxLines: 6,
                maxLength: 2000,
                decoration: InputDecoration(
                  labelText: SplyzoLanguageScope.of(context).describeProblem,
                ),
              ),
              if (error != null)
                Text(error!, style: const TextStyle(color: Colors.red)),
              FilledButton(
                onPressed: busy ? null : send,
                child: Text(SplyzoLanguageScope.of(context).sendRequest),
              ),
              const SizedBox(height: 24),
              Text(
                SplyzoLanguageScope.of(context).requests,
                style: Theme.of(context).textTheme.titleLarge,
              ),
              if (!busy && cases.isEmpty)
                Padding(
                  padding: EdgeInsets.all(16),
                  child: Text(SplyzoLanguageScope.of(context).requestsYet),
                ),
              for (final c in cases)
                Card(
                  child: ListTile(
                    title: Text(
                      SplyzoLanguageScope.of(
                        context,
                      ).supportTopicLabel('${c['subject']}'),
                    ),
                    subtitle: Text(
                      '${SplyzoLanguageScope.of(context).statusLabel('${c['status']}')}\n${c['description']}',
                    ),
                    isThreeLine: true,
                    trailing: const Icon(Icons.chevron_right),
                    onTap: () async {
                      await Navigator.push(
                        context,
                        MaterialPageRoute(
                          builder: (_) =>
                              _SupportThread(call: widget.call, id: c['id']),
                        ),
                      );
                      if (mounted) await load();
                    },
                  ),
                ),
              if (cursor != null)
                TextButton(
                  onPressed: busy ? null : () => load(more: true),
                  child: Text(
                    SplyzoLanguageScope.of(context).loadOlderRequests,
                  ),
                ),
            ],
          ),
        ),
      );
}

class _SupportThread extends StatefulWidget {
  const _SupportThread({required this.call, required this.id});
  final SupportCall call;
  final String id;
  @override
  State<_SupportThread> createState() => _SupportThreadState();
}

class _SupportThreadState extends State<_SupportThread> {
  final reply = TextEditingController();
  Map<String, dynamic>? request;
  List<dynamic> notes = [];
  String? cursor, error;
  bool busy = false;
  final _seenCursors = <String>{};
  int _generation = 0;
  @override
  void initState() {
    super.initState();
    load();
  }

  @override
  void dispose() {
    reply.dispose();
    super.dispose();
  }

  Future<void> load({bool more = false}) async {
    final generation = ++_generation;
    if (!more) _seenCursors.clear();
    setState(() => busy = true);
    try {
      final r = (await widget.call(
        'GET',
        '/v1/support-cases/${widget.id}?limit=30${more && cursor != null ? '&after=${Uri.encodeQueryComponent(cursor!)}' : ''}',
      ))['data'] as Map<String, dynamic>;
      if (!mounted || generation != _generation) return;
      final rows = _rows(r['notes']);
      final next = _nextCursor(r['nextNotesCursor']);
      if (next != null && !_seenCursors.add(next)) {
        throw const FormatException('repeated cursor');
      }
      setState(() {
        request = r;
        notes = more ? _appendUnique(notes, rows) : _appendUnique([], rows);
        cursor = next;
        error = null;
      });
    } catch (e) {
      if (mounted && generation == _generation) {
        setState(() {
          error = SplyzoLanguageScope.stringsOf(context).couldNotOpen;
          if (more) cursor = null;
        });
      }
    }
    if (mounted && generation == _generation) {
      setState(() => busy = false);
    }
  }

  Future<void> send() async {
    if (busy || reply.text.trim().isEmpty) return;
    setState(() => busy = true);
    try {
      await widget.call('POST', '/v1/support-cases/${widget.id}/replies', {
        'message': reply.text.trim(),
      });
      if (!mounted) return;
      reply.clear();
      await load();
    } catch (e) {
      if (mounted)
        setState(() {
          error = SplyzoLanguageScope.of(context).couldNotOpen;
          busy = false;
        });
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(
          title: Text(
            request?['subject'] is String &&
                    (request!['subject'] as String).trim().isNotEmpty
                ? SplyzoLanguageScope.of(
                    context,
                  ).supportTopicLabel(request!['subject'] as String)
                : SplyzoLanguageScope.of(context).requestUpdates,
          ),
        ),
        body: ListView(
          padding: const EdgeInsets.all(20),
          children: [
            if (request != null) ...[
              Text(
                SplyzoLanguageScope.of(
                  context,
                ).statusLabel('${request!['status']}'),
                style: Theme.of(context).textTheme.titleLarge,
              ),
              Text('${request!['description'] ?? ''}'),
              const SizedBox(height: 16),
            ],
            if (error != null)
              Text(error!, style: const TextStyle(color: Colors.red)),
            for (final n in notes)
              Card(
                child: Padding(
                  padding: const EdgeInsets.all(12),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        n['fromSupport'] == true
                            ? SplyzoLanguageScope.of(context).supportTeam
                            : SplyzoLanguageScope.of(context).you,
                        style: Theme.of(context).textTheme.labelLarge,
                      ),
                      Text('${n['message'] ?? ''}'),
                    ],
                  ),
                ),
              ),
            if (cursor != null)
              TextButton(
                onPressed: busy ? null : () => load(more: true),
                child: Text(SplyzoLanguageScope.of(context).loadOlderReplies),
              ),
            TextField(
              controller: reply,
              enabled: !busy,
              minLines: 2,
              maxLines: 5,
              maxLength: 2000,
              decoration: InputDecoration(
                labelText: SplyzoLanguageScope.of(context).replySupport,
              ),
            ),
            FilledButton(
              onPressed: busy ? null : send,
              child: Text(SplyzoLanguageScope.of(context).sendReply),
            ),
          ],
        ),
      );
}
