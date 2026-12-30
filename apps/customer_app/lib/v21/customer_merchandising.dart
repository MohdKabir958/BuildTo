import 'package:flutter/material.dart';
import 'customer_api.dart';
import 'customer_catalog.dart';
import 'customer_design.dart';
import 'customer_deals.dart';
import 'customer_workspace.dart';
import 'package:splyzo_ui/splyzo_ui.dart';

class HomeFeedSection extends StatelessWidget {
  const HomeFeedSection({super.key, required this.kind, required this.title});
  final String kind, title;

  @override
  Widget build(BuildContext context) {
    final session = CustomerScope.of(context);
    final address = session.address?['id']?.toString();
    if (!session.signedIn || address == null) {
      return _FeedNotice(
        title: title,
        message: SplyzoLanguageScope.of(
          context,
        ).chooseDeliveryLocationSeeAvailableMaterials,
        actionLabel: SplyzoLanguageScope.of(context).chooseLocation,
        action: () => push(context, const AddressesPage()),
      );
    }
    return _HomeFeed(
      key: ValueKey('${session.addressScope}|$kind|${session.homeAreaId}'),
      kind: kind,
      title: title,
      address: address,
    );
  }
}

class _FeedNotice extends StatelessWidget {
  const _FeedNotice({
    required this.title,
    required this.message,
    required this.actionLabel,
    required this.action,
  });
  final String title, message, actionLabel;
  final VoidCallback action;
  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(top: 12, bottom: 4),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(title, style: Theme.of(context).textTheme.titleLarge),
            const SizedBox(height: 8),
            Panel(
              padding: 12,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(message, style: const TextStyle(color: muted)),
                  TextButton(onPressed: action, child: Text(actionLabel)),
                ],
              ),
            ),
          ],
        ),
      );
}

class _HomeFeed extends StatefulWidget {
  const _HomeFeed({
    super.key,
    required this.kind,
    required this.title,
    required this.address,
  });
  final String kind, title, address;

  @override
  State<_HomeFeed> createState() => _HomeFeedState();
}

class _HomeFeedState extends State<_HomeFeed> {
  Future<Data>? request;
  String get capability =>
      widget.kind == 'deals' ? 'home.daily-deals' : 'home.${widget.kind}';

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    request ??= load();
  }

  Future<Data> load() async {
    final session = CustomerScope.of(context);
    final api = session.api;
    final area = session.homeAreaId;
    if (!await api.supports(capability)) return {'unsupported': true};
    // allPages fails loudly on a capped list, so a single shown area is
    // only auto-selected when the list is known complete.
    final areas = await api.allPages(
      '/api/v2/me/addresses/${widget.address}/areas',
    );
    final selected = areas.any((a) => a['id'] == area)
        ? area
        : areas.length == 1
            ? field(areas.single, 'id')
            : null;
    if (selected == null) return {'areas': areas};
    final feed = await homeFeed(api, widget.kind, widget.address, selected);
    return {'areas': areas, 'area': selected, 'feed': feed};
  }

  void reload() {
    final next = load();
    setState(() {
      request = next;
    });
  }

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<Data>(
      future: request,
      builder: (context, snapshot) {
        if (snapshot.connectionState != ConnectionState.done) {
          return Padding(
            padding: const EdgeInsets.all(12),
            child: Text(
              SplyzoLanguageScope.of(
                context,
              ).loadingLine(widget.title.toLowerCase()),
            ),
          );
        }
        if (snapshot.data?['unsupported'] == true && !snapshot.hasError) {
          return _FeedNotice(
            title: widget.title,
            message: SplyzoLanguageScope.of(
              context,
            ).sectionAvailableCurrentService,
            actionLabel: SplyzoLanguageScope.of(context).refresh,
            action: reload,
          );
        }
        final result = snapshot.data ?? {};
        final areas = rows(result['areas']);
        final selected = result['area']?.toString();
        final feed = result['feed'] as CustomerPage?;
        final products = feed?.items ?? const <Data>[];
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const SizedBox(height: 12),
            Text(widget.title, style: Theme.of(context).textTheme.titleLarge),
            if (widget.kind == 'best-selling' &&
                !snapshot.hasError &&
                selected != null)
              Text(
                SplyzoLanguageScope.of(
                  context,
                ).basedVerifiedDeliveredOrdersLastDays,
              ),
            if (snapshot.hasError)
              TextButton(
                onPressed: reload,
                child: Text(
                  SplyzoLanguageScope.of(context).couldLoadTryAgain,
                ),
              )
            else ...[
              if (areas.length > 1)
                DropdownButton<String>(
                  isExpanded: true,
                  value: selected,
                  hint: Text(
                    SplyzoLanguageScope.of(context).chooseDeliveryArea,
                  ),
                  items: [
                    for (final a in areas)
                      DropdownMenuItem(
                        value: field(a, 'id'),
                        child: Text(
                          field(a, 'name'),
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                  ],
                  onChanged: (value) {
                    CustomerScope.of(context).chooseHomeArea(value);
                  },
                ),
              if (areas.isEmpty)
                Text(
                  SplyzoLanguageScope.of(context).verifiedDeliveryAreaAddress,
                )
              else if (selected != null) ...[
                if (products.isEmpty && feed?.capped != true)
                  Text(
                    SplyzoLanguageScope.of(
                      context,
                    ).availableAreaRightNowLine(widget.title.toLowerCase()),
                  )
                else if (products.isNotEmpty)
                  FeedProducts(
                    kind: widget.kind,
                    address: widget.address,
                    area: selected,
                    products: products.take(4).toList(),
                  ),
                MoreItemsDisclosure(show: feed?.capped == true),
                if (products.isNotEmpty || feed?.nextCursor != null)
                  TextButton(
                    onPressed: () => push(
                      context,
                      HomeFeedPage(
                        kind: widget.kind,
                        title: widget.title,
                        address: widget.address,
                        area: selected,
                      ),
                    ),
                    child: Text(
                      SplyzoLanguageScope.of(
                        context,
                      ).seeLine(widget.title.toLowerCase()),
                    ),
                  ),
                TextButton(
                  onPressed: reload,
                  child: Text(SplyzoLanguageScope.of(context).refresh),
                ),
              ],
            ],
          ],
        );
      },
    );
  }
}

Future<CustomerPage> homeFeed(
  CustomerApi api,
  String kind,
  String address,
  String area, {
  String? cursor,
}) async =>
    page(
      await api.call(
        '/api/v2/me/home/$kind',
        query: {
          'addressId': address,
          'areaId': area,
          'limit': '12',
          if (cursor != null) 'cursor': cursor,
        },
      ),
    );

class HomeFeedPage extends StatefulWidget {
  const HomeFeedPage({
    super.key,
    required this.kind,
    required this.title,
    required this.address,
    required this.area,
  });
  final String kind, title, address, area;
  @override
  State<HomeFeedPage> createState() => _HomeFeedPageState();
}

class _HomeFeedPageState extends State<HomeFeedPage> {
  String? cursor;
  final previous = <String?>[];

  @override
  Widget build(BuildContext context) {
    final session = CustomerScope.of(context);
    if (!session.signedIn || session.address?['id'] != widget.address) {
      return Scaffold(
        appBar: AppBar(title: Text(widget.title)),
        body: Center(
          child: Text(
            SplyzoLanguageScope.of(
              context,
            ).deliveryAddressChangedOpenSectionAgain,
          ),
        ),
      );
    }
    return RemotePage<CustomerPage>(
      title: widget.title,
      key: ValueKey('${session.addressScope}|${widget.area}|$cursor'),
      load: () => homeFeed(
        session.api,
        widget.kind,
        widget.address,
        widget.area,
        cursor: cursor,
      ),
      builder: (data, reload) {
        final repeatedCursor = data.nextCursor != null &&
            (data.nextCursor == cursor || previous.contains(data.nextCursor));
        return ListView(
          padding: const EdgeInsets.all(16),
          children: [
            FeedProducts(
              kind: widget.kind,
              address: widget.address,
              area: widget.area,
              products: data.items,
            ),
            MoreItemsDisclosure(show: data.capped || repeatedCursor),
            if (previous.isNotEmpty)
              OutlinedButton(
                onPressed: () => setState(() => cursor = previous.removeLast()),
                child: Text(SplyzoLanguageScope.of(context).previousPage),
              ),
            if (data.nextCursor != null && !repeatedCursor)
              OutlinedButton(
                onPressed: () => setState(() {
                  previous.add(cursor);
                  cursor = data.nextCursor;
                }),
                child: Text(
                  SplyzoLanguageScope.of(context).moreMaterials,
                ),
              ),
          ],
        );
      },
    );
  }
}

class FeedProducts extends StatelessWidget {
  const FeedProducts({
    super.key,
    required this.kind,
    required this.address,
    required this.area,
    required this.products,
  });
  final String kind, address, area;
  final List<Data> products;

  @override
  Widget build(BuildContext context) {
    if (kind != 'deals') {
      return ProductGrid(
        products: products,
        empty: SplyzoLanguageScope.of(context).noMaterialsAvailableRightNow,
      );
    }
    if (products.isEmpty) {
      return EmptyState(
        SplyzoLanguageScope.of(context).dealsRightNow,
        SplyzoLanguageScope.of(context).checkAgainLater,
      );
    }
    return Column(
      children: [
        for (final deal in products)
          DailyDealCard(deal: deal, address: address, area: area),
      ],
    );
  }
}
