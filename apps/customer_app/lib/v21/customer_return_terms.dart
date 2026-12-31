import 'package:flutter/material.dart';
import 'customer_api.dart';
import 'customer_design.dart';
import 'package:splyzo_ui/splyzo_ui.dart';

class ReturnTerms extends StatelessWidget {
  const ReturnTerms({super.key, required this.policy, this.saved = false});
  final Data policy;
  final bool saved;

  @override
  Widget build(BuildContext context) {
    if (policy.isEmpty ||
        policy['returnsAllowed'] is! bool ||
        policy['exchangeAllowed'] is! bool) {
      return Text(
        saved
            ? SplyzoLanguageScope.of(context).returnTermsWereRecordedItemContact
            : SplyzoLanguageScope.of(
                context,
              ).returnTermsConfirmedContactSupportBuying,
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          saved
              ? SplyzoLanguageScope.of(context).returnTermsPurchase
              : SplyzoLanguageScope.of(context).returnExchangeTerms,
          style: const TextStyle(fontWeight: FontWeight.w700),
        ),
        if (field(policy, 'title').isNotEmpty) Text(field(policy, 'title')),
        Text(
          policy['returnsAllowed'] == true
              ? SplyzoLanguageScope.of(
                  context,
                ).returnsAllowedSubjectConditionsBelow
              : SplyzoLanguageScope.of(
                  context,
                ).standardReturnsAllowedUnderTheseTerms,
        ),
        Text(
          policy['exchangeAllowed'] == true
              ? SplyzoLanguageScope.of(
                  context,
                ).exchangeAvailableSubjectConditions
              : SplyzoLanguageScope.of(context).standardExchangeOffered,
        ),
        if (policy['windowDays'] != null &&
            (policy['returnsAllowed'] == true ||
                policy['exchangeAllowed'] == true))
          Text(
            SplyzoLanguageScope.of(
              context,
            ).windowDaysLine(policy['windowDays']),
          ),
        for (final pair in [
          (SplyzoLanguageScope.of(context).conditions, 'conditions'),
          (SplyzoLanguageScope.of(context).exclusions, 'exclusions'),
          (SplyzoLanguageScope.of(context).howGetHelp, 'supportInstructions'),
        ])
          if (field(policy, pair.$2).isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 6),
              child: Text('${pair.$1}: ${field(policy, pair.$2)}'),
            ),
        Text(
          SplyzoLanguageScope.of(
            context,
          ).contactSupportDamagedIncorrectMaterials,
          style: const TextStyle(color: muted, fontSize: 12),
        ),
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
    return object(
      await api.call(
        '/api/v2/catalog/listings/${widget.listingId}/return-policy',
        authenticated: false,
      ),
    );
  }

  @override
  Widget build(BuildContext context) => FutureBuilder<Data>(
        future: request,
        builder: (context, snapshot) {
          if (snapshot.connectionState != ConnectionState.done) {
            return Text(SplyzoLanguageScope.of(context).checkingReturnTerms);
          }
          if (snapshot.hasError) {
            return TextButton(
              onPressed: () {
                final next = load();
                setState(() {
                  request = next;
                });
              },
              child: Text(
                SplyzoLanguageScope.of(context).couldLoadReturnTermsTryAgain,
              ),
            );
          }
          return ReturnTerms(
            policy: snapshot.data?['status'] == 'REVIEWED'
                ? object(snapshot.data?['policy'])
                : {},
          );
        },
      );
}
