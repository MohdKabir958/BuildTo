import 'package:flutter/material.dart';
import 'customer_api.dart';
import 'customer_catalog.dart';
import 'customer_design.dart';
import 'customer_deals.dart';
import 'customer_workspace.dart';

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
          message:
              'Choose a delivery location to see available materials and offers.',
          actionLabel: 'Choose location',
          action: () => push(context, const AddressesPage()));
    }
    return _HomeFeed(
      key: ValueKey('${session.epoch}|$address|$kind|${session.homeAreaId}'),
      kind: kind,
      title: title,
      address: address,
    );
  }
}

class _FeedNotice extends StatelessWidget {
  const _FeedNotice(
      {required this.title,
      required this.message,
      required this.actionLabel,
      required this.action});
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
                  ]),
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
    final areas = rows(await api.call(
      '/api/v2/me/addresses/${widget.address}/areas',
    ));
    final selected = areas.any((a) => a['id'] == area)
        ? area
        : areas.length == 1
            ? field(areas.single, 'id')
            : null;
    if (selected == null) return {'areas': areas};
    final page = await homeFeed(api, widget.kind, widget.address, selected);
    return {'areas': areas, 'area': selected, 'page': page};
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
        if (snapshot.connectionState != ConnectionState.done &&
            !snapshot.hasData) {
          return Padding(
            padding: const EdgeInsets.all(12),
            child: Text('Loading ${widget.title.toLowerCase()}…'),
          );
        }
        if (snapshot.data?['unsupported'] == true && !snapshot.hasError) {
          return _FeedNotice(
              title: widget.title,
              message: 'This section is not available on the current service.',
              actionLabel: 'Refresh',
              action: reload);
        }
        final result = snapshot.data ?? {};
        final areas = rows(result['areas']);
        final selected = result['area']?.toString();
        final products = rows(result['page']);
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const SizedBox(height: 12),
            Text(widget.title, style: Theme.of(context).textTheme.titleLarge),
            if (widget.kind == 'best-selling' &&
                !snapshot.hasError &&
                selected != null)
              const Text(
                  'Based on verified delivered orders in the last 30 days.'),
            if (snapshot.hasError)
              TextButton(
                  onPressed: reload,
                  child: const Text('Could not load. Try again'))
            else ...[
              if (areas.length > 1)
                DropdownButton<String>(
                  isExpanded: true,
                  value: selected,
                  hint: const Text('Choose delivery area'),
                  items: [
                    for (final a in areas)
                      DropdownMenuItem(
                        value: field(a, 'id'),
                        child: Text(field(a, 'name'),
                            overflow: TextOverflow.ellipsis),
                      ),
                  ],
                  onChanged: (value) {
                    CustomerScope.of(context).chooseHomeArea(value);
                  },
                ),
              if (areas.isEmpty)
                const Text('No verified delivery area for this address.')
              else if (selected != null) ...[
                if (products.isEmpty)
                  Text(
                      'No ${widget.title.toLowerCase()} available for this area right now.')
                else
                  FeedProducts(
                      kind: widget.kind,
                      address: widget.address,
                      area: selected,
                      products: products.take(4).toList()),
                if (products.isNotEmpty)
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
                    child: Text('See all ${widget.title.toLowerCase()}'),
                  ),
                TextButton(onPressed: reload, child: const Text('Refresh')),
              ],
            ],
          ],
        );
      },
    );
  }
}

Future<Data> homeFeed(
  CustomerApi api,
  String kind,
  String address,
  String area, {
  String? cursor,
}) async =>
    object(await api.call(
      '/api/v2/me/home/$kind',
      query: {
        'addressId': address,
        'areaId': area,
        'limit': '12',
        if (cursor != null) 'cursor': cursor,
      },
    ));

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
        body: const Center(
            child: Text('Delivery address changed. Open this section again.')),
      );
    }
    return RemotePage<Data>(
      title: widget.title,
      key: ValueKey('${session.epoch}|$cursor'),
      load: () => homeFeed(
        session.api,
        widget.kind,
        widget.address,
        widget.area,
        cursor: cursor,
      ),
      builder: (data, reload) => ListView(
        padding: const EdgeInsets.all(16),
        children: [
          FeedProducts(
              kind: widget.kind,
              address: widget.address,
              area: widget.area,
              products: rows(data)),
          if (previous.isNotEmpty)
            OutlinedButton(
              onPressed: () => setState(() => cursor = previous.removeLast()),
              child: const Text('Previous page'),
            ),
          if (data['nextCursor'] != null)
            OutlinedButton(
              onPressed: () => setState(() {
                previous.add(cursor);
                cursor = field(data, 'nextCursor');
              }),
              child: const Text('More materials'),
            ),
        ],
      ),
    );
  }
}

class FeedProducts extends StatelessWidget {
  const FeedProducts(
      {super.key,
      required this.kind,
      required this.address,
      required this.area,
      required this.products});
  final String kind, address, area;
  final List<Data> products;

  @override
  Widget build(BuildContext context) {
    if (kind != 'deals') {
      return ProductGrid(
          products: products, empty: 'No materials available right now.');
    }
    if (products.isEmpty) {
      return const EmptyState('No deals right now', 'Check again later.');
    }
    return Column(
      children: [
        for (final deal in products)
          DailyDealCard(deal: deal, address: address, area: area),
      ],
    );
  }
}
