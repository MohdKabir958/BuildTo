import 'package:flutter/material.dart';
import 'customer_api.dart';
import 'customer_design.dart';

class ReturnTerms extends StatelessWidget {
  const ReturnTerms({super.key, required this.policy, this.saved = false});
  final Data policy;
  final bool saved;

  @override
  Widget build(BuildContext context) {
    if (policy.isEmpty ||
        policy['returnsAllowed'] is! bool ||
        policy['exchangeAllowed'] is! bool) {
      return Text(saved
          ? 'Return terms were not recorded for this item. Contact support for help.'
          : 'Return terms are not confirmed. Contact support before buying.');
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(saved ? 'Return terms at purchase' : 'Return and exchange terms',
            style: const TextStyle(fontWeight: FontWeight.w700)),
        if (field(policy, 'title').isNotEmpty) Text(field(policy, 'title')),
        Text(policy['returnsAllowed'] == true
            ? 'Returns allowed subject to the conditions below'
            : 'Standard returns not allowed under these terms'),
        Text(policy['exchangeAllowed'] == true
            ? 'Exchange available subject to conditions'
            : 'Standard exchange not offered'),
        if (policy['windowDays'] != null &&
            (policy['returnsAllowed'] == true ||
                policy['exchangeAllowed'] == true))
          Text('Window: ${policy['windowDays']} days'),
        for (final pair in [
          ('Conditions', 'conditions'),
          ('Exclusions', 'exclusions'),
          ('How to get help', 'supportInstructions')
        ])
          if (field(policy, pair.$2).isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 6),
              child: Text('${pair.$1}: ${field(policy, pair.$2)}'),
            ),
        const Text('Contact support for damaged or incorrect materials.',
            style: TextStyle(color: muted, fontSize: 12)),
      ],
    );
  }
}

class OfferReturnTerms extends StatefulWidget {
  const OfferReturnTerms(this.listingId, {super.key});
  final String listingId;
  @override
  State<OfferReturnTerms> createState() => _OfferReturnTermsState();
}

class _OfferReturnTermsState extends State<OfferReturnTerms> {
  Future<Data>? request;
  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    request ??= load();
  }

  Future<Data> load() async {
    final api = CustomerScope.of(context).api;
    if (!await api.supports('returns.policy-admin')) return {};
    return object(await api.call(
        '/api/v2/catalog/listings/${widget.listingId}/return-policy',
        authenticated: false));
  }

  @override
  Widget build(BuildContext context) => FutureBuilder<Data>(
        future: request,
        builder: (context, snapshot) {
          if (snapshot.connectionState != ConnectionState.done) {
            return const Text('Checking return terms…');
          }
          if (snapshot.hasError) {
            return TextButton(
              onPressed: () {
                final next = load();
                setState(() {
                  request = next;
                });
              },
              child: const Text('Could not load return terms. Try again'),
            );
          }
          return ReturnTerms(
              policy: snapshot.data?['status'] == 'REVIEWED'
                  ? object(snapshot.data?['policy'])
                  : {});
        },
      );
}
