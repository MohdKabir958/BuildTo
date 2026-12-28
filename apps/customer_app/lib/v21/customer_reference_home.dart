import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:splyzo_ui/splyzo_ui.dart';

import 'customer_api.dart';
import 'customer_design.dart';
import 'customer_catalog.dart';
import 'customer_workspace.dart';
import 'customer_merchandising.dart';
import 'customer_orders.dart';

/// Navy / orange design language taken from the approved customer mockups.
/// Keep labels and prices dynamic: screenshot examples are not live suppliers.
abstract final class SplyzoReferenceColors {
  static const navy = SplyzoColors.primaryDark;
  static const deepBlue = SplyzoColors.primaryDark;
  static const orange = SplyzoColors.orangeDark;
  static const field = SplyzoColors.mintSoft;
  static const border = SplyzoColors.mintSoft;
  static const secondary = SplyzoColors.primaryDark;
}

class SplyzoReferenceLogo extends StatelessWidget {
  const SplyzoReferenceLogo({super.key, this.large = false});
  final bool large;

  @override
  Widget build(BuildContext context) {
    return Align(
      alignment: Alignment.centerLeft,
      child: ConstrainedBox(
        constraints: BoxConstraints(maxWidth: large ? 240 : 180),
        child: Image.asset(
          'assets/images/splyzo_appbar_logo.webp',
          key: const Key('splyzo-customer-appbar-logo'),
          height: large ? 55 : 42,
          fit: BoxFit.contain,
          alignment: Alignment.centerLeft,
          filterQuality: FilterQuality.high,
          semanticLabel: 'Splyzo',
        ),
      ),
    );
  }
}

class SplyzoReferenceBanner extends StatelessWidget {
  const SplyzoReferenceBanner({super.key, this.auth = false});
  final bool auth;

  @override
  Widget build(BuildContext context) {
    final largeText = MediaQuery.textScalerOf(context).scale(14) / 14;
    // Banner text is decorative marketing; one clear semantics label.
    return Semantics(
      label: auth
          ? 'Splyzo. Building materials from trusted suppliers.'
          : 'Splyzo. Building materials from trusted suppliers.',
      child: ExcludeSemantics(child: _banner(context, largeText)),
    );
  }

  Widget _banner(BuildContext context, double largeText) {
    if (largeText > 1.3) {
      return Container(
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(
          color: SplyzoReferenceColors.deepBlue,
          borderRadius: BorderRadius.circular(20),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              auth
                  ? 'India’s Trusted Building Materials Marketplace'
                  : 'Building Materials From Trusted Suppliers',
              style: const TextStyle(
                fontSize: 16,
                color: Colors.white,
                fontWeight: FontWeight.w800,
              ),
            ),
            const SizedBox(height: 8),
            const Text('Verified Suppliers · On-time Delivery',
                style: TextStyle(color: Colors.white, fontSize: 12)),
          ],
        ),
      );
    }
    return AspectRatio(
      aspectRatio: (auth ? 2.7 : 3.0) / math.max(1.0, largeText),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(20),
        child: LayoutBuilder(
          builder: (context, constraints) {
            final compact = constraints.maxWidth < 370;
            return Stack(
              fit: StackFit.expand,
              children: [
                const ColoredBox(color: SplyzoReferenceColors.deepBlue),
                Positioned.fill(
                  child: Image.asset(
                    'assets/images/construction_hero_banner.jpg',
                    fit: BoxFit.cover,
                    alignment: Alignment.centerRight,
                  ),
                ),
                const DecoratedBox(
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      colors: [
                        SplyzoColors.primaryDark,
                        SplyzoColors.primaryDark,
                        SplyzoColors.primaryDark,
                        SplyzoColors.shadow,
                      ],
                      stops: [0, .40, .65, 1],
                    ),
                  ),
                ),
                Positioned(
                  top: -30,
                  bottom: -30,
                  left: constraints.maxWidth * .60,
                  child: Container(
                    width: 5,
                    decoration: const BoxDecoration(
                      // accentOnFresh, not primaryText: green-on-green on the
                      // primaryDark banner gradient had no contrast.
                      color: SplyzoColors.accentOnFresh,
                      borderRadius: BorderRadius.all(Radius.circular(14)),
                    ),
                    transform: Matrix4.skewX(-.24),
                  ),
                ),
                Padding(
                  padding: EdgeInsets.all(compact ? 16 : 20),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Text.rich(
                        TextSpan(
                          children: auth
                              ? const [
                                  TextSpan(text: 'India’s Trusted\n'),
                                  TextSpan(
                                    text: 'Building Materials\n',
                                    style: TextStyle(
                                        color: SplyzoColors.accentOnFresh),
                                  ),
                                  TextSpan(text: 'Marketplace'),
                                ]
                              : const [
                                  TextSpan(text: 'Building Materials\nFrom '),
                                  TextSpan(
                                    text: 'Trusted Suppliers',
                                    style: TextStyle(
                                        color: SplyzoColors.accentOnFresh),
                                  ),
                                ],
                        ),
                        maxLines: largeText > 1.3 ? null : (auth ? 3 : 2),
                        style: TextStyle(
                          fontSize: compact ? 16 : 20,
                          fontWeight: FontWeight.w900,
                          color: Colors.white,
                          height: 1.25,
                          letterSpacing: -.6,
                        ),
                      ),
                      const SizedBox(height: 12),
                      FittedBox(
                        alignment: Alignment.centerLeft,
                        fit: BoxFit.scaleDown,
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(
                              Icons.verified_user_outlined,
                              size: compact ? 12 : 15,
                              color: SplyzoColors.accentOnFresh,
                            ),
                            const SizedBox(width: 3),
                            Text(
                              'Verified Suppliers',
                              style: TextStyle(
                                fontSize: compact ? 7.5 : 9,
                                color: Colors.white,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                            SizedBox(width: compact ? 10 : 15),
                            Icon(
                              Icons.local_shipping_outlined,
                              size: compact ? 14 : 17,
                              color: SplyzoColors.accentOnFresh,
                            ),
                            const SizedBox(width: 3),
                            Text(
                              'On-time Delivery',
                              style: TextStyle(
                                fontSize: compact ? 7.5 : 9,
                                color: Colors.white,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            );
          },
        ),
      ),
    );
  }
}

/// A homepage announcement is optional, public, and explicitly published by
/// an authorized content editor. It never applies a discount to a cart.
class PublishedHomeAnnouncement extends StatefulWidget {
  const PublishedHomeAnnouncement({super.key});

  @override
  State<PublishedHomeAnnouncement> createState() =>
      _PublishedHomeAnnouncementState();
}

class _PublishedHomeAnnouncementState extends State<PublishedHomeAnnouncement> {
  static const slug = 'home-promotion-banner';
  Future<Data?>? _content;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _content ??= _load(CustomerScope.of(context).api);
  }

  Future<Data?> _load(CustomerApi api) async {
    try {
      final page =
          object(await api.call('/api/v2/content/$slug', authenticated: false));
      if (field(page, 'slug') != slug ||
          field(page, 'title').trim().isEmpty ||
          field(page, 'body').trim().isEmpty) {
        return null;
      }
      return page;
    } catch (_) {
      // A missing optional announcement must not block catalog browsing.
      return null;
    }
  }

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<Data?>(
      future: _content,
      builder: (context, snapshot) {
        final page = snapshot.data;
        if (page == null) return const SizedBox.shrink();
        return Padding(
          padding: const EdgeInsets.only(top: 12),
          child: Panel(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Icon(Icons.campaign_outlined, color: accent),
                const SizedBox(height: 8),
                Text(field(page, 'title'),
                    style: Theme.of(context).textTheme.titleMedium),
                const SizedBox(height: 6),
                Text(field(page, 'body'),
                    maxLines: 3, overflow: TextOverflow.ellipsis),
                TextButton(
                  onPressed: () =>
                      push(context, const ContentPage(slug, 'Announcement')),
                  child: const Text('Read full announcement'),
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}

class SplyzoReferenceHome extends StatefulWidget {
  const SplyzoReferenceHome({super.key, this.onChooseLocation});
  final Future<void> Function()? onChooseLocation;
  @override
  State<SplyzoReferenceHome> createState() => _SplyzoReferenceHomeState();
}

class _HomeContent {
  const _HomeContent(this.categories, this.products, this.suppliers);
  final List<Data>? categories, products, suppliers;
}

class _SplyzoReferenceHomeState extends State<SplyzoReferenceHome> {
  Future<_HomeContent>? _future;
  final search = TextEditingController();
  String? _scopeKey;
  int _feedRevision = 0;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final scope = CustomerScope.of(context);
    final key = scope.addressScope;
    if (_future == null || _scopeKey != key) {
      final changed = _scopeKey != null && _scopeKey != key;
      _scopeKey = key;
      _future = _fetch();
      if (changed) _feedRevision++;
    }
  }

  Future<_HomeContent> _fetch() async {
    final scope = CustomerScope.of(context);
    final api = scope.api;
    final addressId = scope.address?['id']?.toString();
    final signedIn = scope.signedIn;
    Future<List<Data>?> safeCategories() async {
      try {
        return await api.categories();
      } catch (_) {
        return null;
      }
    }

    Future<List<Data>?> safeProducts() async {
      try {
        return rows(await api.products(addressId: addressId));
      } catch (_) {
        return null;
      }
    }

    Future<List<Data>?> safeSuppliers() async {
      if (addressId == null || !signedIn) return [];
      try {
        return rows(await api.nearbySuppliers(addressId));
      } catch (_) {
        return null;
      }
    }

    final values = await Future.wait<List<Data>?>([
      safeCategories(),
      safeProducts(),
      safeSuppliers(),
    ]);
    return _HomeContent(values[0], values[1], values[2]);
  }

  Future<void> _reload() async {
    final next = _fetch();
    setState(() {
      _future = next;
      _feedRevision++;
    });
    await next;
  }

  @override
  void dispose() {
    search.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final scope = CustomerScope.of(context);
    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 680),
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(14, 13, 13, 9),
              child: LayoutBuilder(builder: (context, constraints) {
                final stacked = constraints.maxWidth < 340 ||
                    MediaQuery.textScalerOf(context).scale(12) > 17;
                final location = Material(
                  color: Colors.white,
                  shape: const StadiumBorder(
                    side: BorderSide(color: SplyzoReferenceColors.border),
                  ),
                  child: InkWell(
                    key: const Key('reference-location'),
                    customBorder: const StadiumBorder(),
                    onTap: () {
                      final choose = widget.onChooseLocation;
                      if (choose == null) {
                        push(context, const AddressesPage());
                      } else {
                        choose();
                      }
                    },
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(minHeight: 48),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 12,
                          vertical: 8,
                        ),
                        child: Row(
                          children: [
                            const Icon(Icons.location_on_rounded,
                                color: SplyzoReferenceColors.orange, size: 20),
                            const SizedBox(width: 6),
                            Expanded(
                              child: Text(
                                scope.address == null
                                    ? SplyzoLanguageScope.of(context)
                                        .chooseAddressFirst
                                    : field(
                                        scope.address!,
                                        'locality',
                                        field(scope.address!, 'label',
                                            'Your site')),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(
                                  fontSize: 12.5,
                                  fontWeight: FontWeight.w800,
                                  color: SplyzoReferenceColors.navy,
                                ),
                              ),
                            ),
                            const Icon(Icons.keyboard_arrow_down_rounded,
                                size: 18, color: SplyzoReferenceColors.navy),
                          ],
                        ),
                      ),
                    ),
                  ),
                );
                final notifications = NotificationBellButton(
                  color: SplyzoReferenceColors.navy,
                  onPressed: () => push(context, const NotificationsPage()),
                );
                if (stacked) {
                  return Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Row(children: [
                        const Expanded(child: SplyzoReferenceLogo()),
                        notifications,
                      ]),
                      const SizedBox(height: 6),
                      location,
                    ],
                  );
                }
                return Row(children: [
                  const Expanded(child: SplyzoReferenceLogo()),
                  const SizedBox(width: 8),
                  Expanded(child: location),
                  notifications,
                ]);
              }),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(14, 0, 14, 13),
              child: TextField(
                key: const Key('reference-search'),
                controller: search,
                textInputAction: TextInputAction.search,
                onSubmitted: (value) {
                  if (value.trim().isNotEmpty) {
                    push(context, CatalogPage(search: value.trim()));
                  }
                },
                style: const TextStyle(fontSize: 13),
                decoration: InputDecoration(
                  hintText: SplyzoLanguageScope.of(context).searchMaterials,
                  prefixIcon: const Icon(
                    Icons.search_rounded,
                    color: SplyzoReferenceColors.navy,
                    size: 24,
                  ),
                  suffixIcon: IconButton(
                    tooltip: SplyzoLanguageScope.of(context).searchMaterials,
                    icon: const Icon(
                      Icons.search_rounded,
                      color: SplyzoReferenceColors.secondary,
                    ),
                    onPressed: () =>
                        push(context, CatalogPage(search: search.text.trim())),
                  ),
                  filled: true,
                  fillColor: Colors.white,
                  contentPadding: const EdgeInsets.symmetric(
                    horizontal: 16,
                    vertical: 15,
                  ),
                  isDense: true,
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(16),
                    borderSide: const BorderSide(
                      color: SplyzoReferenceColors.border,
                    ),
                  ),
                  enabledBorder: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(16),
                    borderSide: const BorderSide(
                      color: SplyzoReferenceColors.border,
                    ),
                  ),
                ),
              ),
            ),
            Expanded(
              child: FutureBuilder<_HomeContent>(
                future: _future,
                builder: (context, snapshot) {
                  // FutureBuilder keeps the previous snapshot while a new
                  // future loads; after an address change that is stale
                  // data for the old address, so never render it.
                  final loading =
                      snapshot.connectionState != ConnectionState.done;
                  final data = loading ? null : snapshot.data;
                  return RefreshIndicator(
                    onRefresh: _reload,
                    child: ListView(
                      key: const Key('reference-home-scroll'),
                      physics: const AlwaysScrollableScrollPhysics(),
                      padding: const EdgeInsets.fromLTRB(12, 4, 12, 22),
                      children: [
                        const SplyzoReferenceBanner(),
                        const SizedBox(height: 16),
                        _QuickActions(),
                        PublishedHomeAnnouncement(
                          key: ValueKey('announcement-$_feedRevision'),
                        ),
                        const SizedBox(height: 8),
                        _SectionTitle(
                          title: SplyzoLanguageScope.of(context).shopByCategory,
                          action: SplyzoLanguageScope.of(context).seeAll,
                          onTap: () => push(
                            context,
                            Scaffold(
                              appBar: AppBar(
                                  title: Text(SplyzoLanguageScope.of(context)
                                      .categories)),
                              body: const SafeArea(
                                child: CustomerHome(categoriesOnly: true),
                              ),
                            ),
                          ),
                        ),
                        if (!loading && data?.categories == null)
                          _HomeRetry('Could not load categories.', _reload)
                        else
                          _Categories(
                            categories: data?.categories ?? [],
                            loading: loading,
                          ),
                        _SectionTitle(
                          title: 'Nearby Suppliers',
                          action: 'See All',
                          onTap: () => push(
                            context,
                            Scaffold(
                              appBar: AppBar(
                                title: const Text('Nearby Suppliers'),
                              ),
                              body: const SafeArea(
                                child: NearbySupplierBrowser(),
                              ),
                            ),
                          ),
                        ),
                        if (scope.address == null || !scope.signedIn)
                          Column(
                            children: [
                              const _EmptyRow(
                                'Choose your delivery address to see nearby suppliers.',
                                icon: Icons.location_on_outlined,
                              ),
                              TextButton(
                                onPressed: () {
                                  final choose = widget.onChooseLocation;
                                  if (choose == null) {
                                    push(context, const AddressesPage());
                                  } else {
                                    choose();
                                  }
                                },
                                child: Text(SplyzoLanguageScope.of(context)
                                    .chooseAddressFirst),
                              ),
                            ],
                          )
                        else if (loading)
                          const SizedBox(
                            height: 80,
                            child: Center(child: CircularProgressIndicator()),
                          )
                        else if (data?.suppliers == null)
                          _HomeRetry(
                              'Could not load nearby suppliers.', _reload)
                        else if (data!.suppliers!.isEmpty)
                          const _EmptyRow(
                            'No suppliers deliver to this address yet.',
                            icon: Icons.storefront_outlined,
                          )
                        else
                          for (final supplier in data.suppliers!.take(3))
                            NearbySupplierCard(supplier),
                        HomeFeedSection(
                            key: ValueKey(
                                'deals-$_feedRevision-${scope.addressScope}'),
                            kind: 'deals',
                            title: 'Deal of the Day'),
                        HomeFeedSection(
                            key: ValueKey(
                                'featured-$_feedRevision-${scope.addressScope}'),
                            kind: 'featured',
                            title: 'Featured Products'),
                        HomeFeedSection(
                            key: ValueKey(
                                'best-selling-$_feedRevision-${scope.addressScope}'),
                            kind: 'best-selling',
                            title: 'Best Selling Products'),
                        _SectionTitle(
                          title:
                              SplyzoLanguageScope.of(context).exploreMaterials,
                          action: SplyzoLanguageScope.of(context).seeAll,
                          onTap: () => push(context, const CatalogPage()),
                        ),
                        if (data == null &&
                            snapshot.connectionState != ConnectionState.done)
                          const SizedBox(
                            height: 115,
                            child: Center(child: CircularProgressIndicator()),
                          )
                        else if (data?.products == null)
                          _HomeRetry('Could not load materials.', _reload)
                        else if (data!.products!.isEmpty)
                          const _EmptyRow(
                            'Products and live prices will appear here.',
                            icon: Icons.inventory_2_outlined,
                          )
                        else
                          SizedBox(
                            height: 138,
                            child: ListView.separated(
                              scrollDirection: Axis.horizontal,
                              itemCount: math.min(8, data.products!.length),
                              separatorBuilder: (_, __) =>
                                  const SizedBox(width: 8),
                              itemBuilder: (context, index) =>
                                  _MaterialCard(data.products![index]),
                            ),
                          ),
                      ],
                    ),
                  );
                },
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// TGS quick-action row (4 white cards, orange icon, 12pt w800 label),
/// wired only to real BuildTo pages.
class _QuickActions extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    final strings = SplyzoLanguageScope.of(context);
    final actions = <(IconData, String, Widget)>[
      (Icons.request_quote_outlined, strings.bulkQuote, const RfqsPage()),
      (Icons.receipt_long_outlined, strings.yourOrders, const OrdersPage()),
      (Icons.local_offer_outlined, strings.savedOffers, const WishlistPage()),
      (Icons.support_agent_outlined, strings.helpSupport, const SupportPage()),
    ];
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        for (var i = 0; i < actions.length; i++) ...[
          if (i > 0) const SizedBox(width: 12),
          Expanded(
            child: InkWell(
              onTap: () => push(context, actions[i].$3),
              borderRadius: BorderRadius.circular(16),
              child: Container(
                constraints: const BoxConstraints(minHeight: 48),
                padding:
                    const EdgeInsets.symmetric(vertical: 16, horizontal: 6),
                decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(16),
                  border: Border.all(color: SplyzoColors.mintSoft),
                ),
                child: Column(
                  children: [
                    Icon(actions[i].$1, color: SplyzoColors.orange, size: 27),
                    const SizedBox(height: 7),
                    Text(
                      actions[i].$2,
                      textAlign: TextAlign.center,
                      maxLines: 2,
                      style: const TextStyle(
                        fontWeight: FontWeight.w800,
                        color: SplyzoColors.textDark,
                        fontSize: 12,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ],
      ],
    );
  }
}

class _SectionTitle extends StatelessWidget {
  const _SectionTitle({
    required this.title,
    required this.action,
    required this.onTap,
  });
  final String title, action;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(top: 22, bottom: 12),
        child: Row(
          children: [
            Container(
              width: 4,
              height: 18,
              decoration: BoxDecoration(
                color: SplyzoColors.orange,
                borderRadius: BorderRadius.circular(2),
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                title,
                style: const TextStyle(
                  color: SplyzoReferenceColors.navy,
                  fontSize: 17,
                  fontWeight: FontWeight.w800,
                  letterSpacing: -.4,
                ),
              ),
            ),
            TextButton(
              onPressed: onTap,
              style: TextButton.styleFrom(
                minimumSize: const Size(48, 48),
                foregroundColor: SplyzoColors.orangeDark,
                padding: const EdgeInsets.only(left: 4),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    action,
                    style: const TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  const SizedBox(width: 4),
                  const Icon(Icons.arrow_forward_rounded, size: 17),
                ],
              ),
            ),
          ],
        ),
      );
}

class _EmptyRow extends StatelessWidget {
  const _EmptyRow(this.message, {required this.icon});
  final String message;
  final IconData icon;
  @override
  Widget build(BuildContext context) => Container(
        constraints: const BoxConstraints(minHeight: 105),
        padding: const EdgeInsets.all(13),
        decoration: BoxDecoration(
          color: SplyzoReferenceColors.field,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: SplyzoReferenceColors.border),
        ),
        child: Row(
          children: [
            Icon(icon, color: SplyzoReferenceColors.navy),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                message,
                style: const TextStyle(
                  color: SplyzoReferenceColors.secondary,
                  fontSize: 12,
                ),
              ),
            ),
          ],
        ),
      );
}

class _HomeRetry extends StatelessWidget {
  const _HomeRetry(this.message, this.reload);
  final String message;
  final Future<void> Function() reload;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 12),
        child: Column(
          children: [
            Text(message, textAlign: TextAlign.center),
            TextButton(onPressed: reload, child: const Text('Try again')),
          ],
        ),
      );
}

class _Categories extends StatelessWidget {
  const _Categories({required this.categories, required this.loading});
  final List<Data> categories;
  final bool loading;

  @override
  Widget build(BuildContext context) {
    if (loading) {
      return const SizedBox(
        height: 160,
        child: Center(child: CircularProgressIndicator()),
      );
    }
    final parents =
        categories.map((c) => c['parentId']).whereType<String>().toSet();
    final roots = categories
        .where((c) => field(c, 'id').isNotEmpty && !parents.contains(c['id']))
        .toList()
      ..sort((a, b) {
        int rank(Data c) =>
            int.tryParse(field(c, 'popularOrder')) ?? 2147483647;
        final order = rank(a).compareTo(rank(b));
        if (order != 0) return order;
        return (int.tryParse(field(a, 'displayOrder')) ?? 0)
            .compareTo(int.tryParse(field(b, 'displayOrder')) ?? 0);
      });
    final photos =
        CategoryThumbnail.uniquePhotos(CustomerScope.of(context).api, roots);
    if (roots.isEmpty) {
      return const _EmptyRow(
        'No categories available yet.',
        icon: Icons.category_outlined,
      );
    }
    return LayoutBuilder(
      builder: (context, constraints) {
        final scale = MediaQuery.textScalerOf(context).scale(12) / 12;
        final columns =
            (constraints.maxWidth / (80 * scale)).floor().clamp(1, 4);
        final width = (constraints.maxWidth - (columns - 1) * 8) / columns;
        return Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            for (final category in photos)
              SizedBox(
                width: width,
                child: Material(
                  color: SplyzoReferenceColors.field,
                  borderRadius: BorderRadius.circular(14),
                  clipBehavior: Clip.antiAlias,
                  child: InkWell(
                    key: Key('reference-category-${field(category, 'id')}'),
                    onTap: () => push(
                      context,
                      CatalogPage(category: field(category, 'id')),
                    ),
                    child: Column(
                      children: [
                        Padding(
                            padding: const EdgeInsets.all(4),
                            child:
                                CategoryThumbnail(category, size: width - 8)),
                        Padding(
                          padding: const EdgeInsets.all(6),
                          child: Text(
                            field(category, 'name'),
                            textAlign: TextAlign.center,
                            style: const TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
          ],
        );
      },
    );
  }
}

class _MaterialCard extends StatelessWidget {
  const _MaterialCard(this.product);
  final Data product;
  @override
  Widget build(BuildContext context) {
    final name = field(product, 'name', 'Material');
    return SizedBox(
      width: 120,
      child: Material(
        color: Colors.white,
        clipBehavior: Clip.antiAlias,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(14),
          side: const BorderSide(color: SplyzoReferenceColors.border),
        ),
        child: InkWell(
          onTap: () => push(context, ProductPage(product)),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(5, 5, 5, 0),
                  child: SizedBox(
                    width: double.infinity,
                    child: ProductPhoto(product, height: 76),
                  ),
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(6, 2, 6, 0),
                child: Text(
                  name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: 10,
                    color: SplyzoReferenceColors.navy,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(6, 3, 6, 6),
                child: Row(
                  children: [
                    Expanded(
                      child: Text(
                        product['fromPrice'] == null
                            ? 'View price'
                            : price(product['fromPrice']),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          color: SplyzoReferenceColors.navy,
                          fontSize: 12,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                    ),
                    Container(
                      decoration: BoxDecoration(
                        color: SplyzoReferenceColors.orange,
                        borderRadius: BorderRadius.circular(9),
                      ),
                      padding: const EdgeInsets.symmetric(
                        horizontal: 7,
                        vertical: 5,
                      ),
                      child: const Text(
                        'View',
                        style: TextStyle(
                          fontSize: 9,
                          fontWeight: FontWeight.w800,
                          color: Colors.white,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
