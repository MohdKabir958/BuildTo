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
    final strings = SplyzoLanguageScope.of(context);
    // Intrinsic height (no fixed AspectRatio): text wraps and the banner
    // grows at 320px / large text scales instead of overflowing.
    return Semantics(
      label: strings.bannerSemantics,
      child: ExcludeSemantics(
        child: ClipRRect(
          borderRadius: BorderRadius.circular(20),
          child: Stack(
            children: [
              const Positioned.fill(
                child: ColoredBox(color: SplyzoReferenceColors.deepBlue),
              ),
              Positioned.fill(
                child: Image.asset(
                  'assets/images/construction_hero_banner.jpg',
                  fit: BoxFit.cover,
                  alignment: Alignment.centerRight,
                ),
              ),
              const Positioned.fill(
                child: DecoratedBox(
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
              ),
              Padding(
                padding: const EdgeInsets.all(18),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      auth ? strings.bannerTitleAuth : strings.bannerTitle,
                      style: const TextStyle(
                        fontSize: 20,
                        fontWeight: FontWeight.w900,
                        color: Colors.white,
                        height: 1.25,
                        letterSpacing: -.6,
                      ),
                    ),
                    const SizedBox(height: 12),
                    Wrap(
                      spacing: 14,
                      runSpacing: 8,
                      children: [
                        _trust(
                          Icons.verified_user_outlined,
                          strings.bannerTrustVerified,
                        ),
                        _trust(
                          Icons.local_shipping_outlined,
                          strings.bannerTrustDelivery,
                        ),
                      ],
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

  Widget _trust(IconData icon, String text) => Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 16, color: SplyzoColors.accentOnFresh),
          const SizedBox(width: 5),
          Flexible(
            child: Text(
              text,
              style: const TextStyle(
                fontSize: 12,
                color: Colors.white,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
        ],
      );
}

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
      final page = object(
        await api.call('/api/v2/content/$slug', authenticated: false),
      );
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
                Text(
                  field(page, 'title'),
                  style: Theme.of(context).textTheme.titleMedium,
                ),
                const SizedBox(height: 6),
                Text(
                  field(page, 'body'),
                  maxLines: 3,
                  overflow: TextOverflow.ellipsis,
                ),
                TextButton(
                  onPressed: () => push(
                      context,
                      ContentPage(
                          slug, SplyzoLanguageScope.of(context).announcement)),
                  child: Text(
                    SplyzoLanguageScope.of(context).readFullAnnouncement,
                  ),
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
  const _HomeContent(
    this.categories,
    this.products,
    this.suppliers, {
    this.productsCapped = false,
    this.suppliersCapped = false,
  });
  final List<Data>? categories, products, suppliers;
  final bool productsCapped, suppliersCapped;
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

    Future<CustomerPage?> safeProducts() async {
      try {
        return await api.products(addressId: addressId);
      } catch (_) {
        return null;
      }
    }

    Future<CustomerPage?> safeSuppliers() async {
      if (addressId == null || !signedIn) {
        return const CustomerPage([], null);
      }
      try {
        return await api.nearbySuppliers(addressId);
      } catch (_) {
        return null;
      }
    }

    // Parallel per-section fetch: each safe* call already converts
    // failure to null for its own section, and running them together
    // means one slow/hanging endpoint cannot delay products behind
    // categories and suppliers (the manual-test "not loading" feel).
    final results = await Future.wait<dynamic>([
      safeCategories(),
      safeProducts(),
      safeSuppliers(),
    ]);
    final categories = results[0] as List<Data>?;
    final products = results[1] as CustomerPage?;
    final suppliers = results[2] as CustomerPage?;
    return _HomeContent(
      categories,
      products?.items,
      suppliers?.items,
      productsCapped: products?.capped ?? false,
      suppliersCapped: suppliers?.capped ?? false,
    );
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
              child: LayoutBuilder(
                builder: (context, constraints) {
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
                              const Icon(
                                Icons.location_on_rounded,
                                color: SplyzoReferenceColors.orange,
                                size: 20,
                              ),
                              const SizedBox(width: 6),
                              Expanded(
                                child: Text(
                                  scope.address == null
                                      ? SplyzoLanguageScope.of(
                                          context,
                                        ).chooseAddressFirst
                                      : field(
                                          scope.address!,
                                          'locality',
                                          field(
                                            scope.address!,
                                            'label',
                                            SplyzoLanguageScope.of(
                                              context,
                                            ).site,
                                          ),
                                        ),
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(
                                    fontSize: 12.5,
                                    fontWeight: FontWeight.w800,
                                    color: SplyzoReferenceColors.navy,
                                  ),
                                ),
                              ),
                              const Icon(
                                Icons.keyboard_arrow_down_rounded,
                                size: 18,
                                color: SplyzoReferenceColors.navy,
                              ),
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
                        Row(
                          children: [
                            const Expanded(child: SplyzoReferenceLogo()),
                            notifications,
                          ],
                        ),
                        const SizedBox(height: 6),
                        location,
                      ],
                    );
                  }
                  return Row(
                    children: [
                      const Expanded(child: SplyzoReferenceLogo()),
                      const SizedBox(width: 8),
                      Expanded(child: location),
                      notifications,
                    ],
                  );
                },
              ),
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
                                title: Text(
                                  SplyzoLanguageScope.of(context).categories,
                                ),
                              ),
                              body: const SafeArea(
                                child: CustomerHome(categoriesOnly: true),
                              ),
                            ),
                          ),
                        ),
                        if (!loading && data?.categories == null)
                          _HomeRetry(
                            SplyzoLanguageScope.of(context).couldLoadCategories,
                            _reload,
                          )
                        else
                          _Categories(
                            categories: data?.categories ?? [],
                            loading: loading,
                          ),
                        _SectionTitle(
                          title: SplyzoLanguageScope.of(
                            context,
                          ).nearbySuppliers,
                          action: SplyzoLanguageScope.of(context).seeAll2,
                          onTap: () => push(
                            context,
                            Scaffold(
                              appBar: AppBar(
                                title: Text(
                                  SplyzoLanguageScope.of(
                                    context,
                                  ).nearbySuppliers,
                                ),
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
                              _EmptyRow(
                                SplyzoLanguageScope.of(
                                  context,
                                ).chooseDeliveryAddressSeeNearbySuppliers,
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
                                child: Text(
                                  SplyzoLanguageScope.of(
                                    context,
                                  ).chooseAddressFirst,
                                ),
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
                            SplyzoLanguageScope.of(
                              context,
                            ).couldLoadNearbySuppliers,
                            _reload,
                          )
                        else if (data!.suppliers!.isEmpty &&
                            !data.suppliersCapped)
                          _EmptyRow(
                            SplyzoLanguageScope.of(
                              context,
                            ).suppliersDeliverAddressYet,
                            icon: Icons.storefront_outlined,
                          )
                        else ...[
                          for (final supplier in data.suppliers!.take(3))
                            NearbySupplierCard(supplier),
                          MoreItemsDisclosure(show: data.suppliersCapped),
                        ],
                        HomeFeedSection(
                          key: ValueKey(
                            'deals-$_feedRevision-${scope.addressScope}',
                          ),
                          kind: 'deals',
                          title: SplyzoLanguageScope.of(context).dealDay,
                        ),
                        HomeFeedSection(
                          key: ValueKey(
                            'featured-$_feedRevision-${scope.addressScope}',
                          ),
                          kind: 'featured',
                          title: SplyzoLanguageScope.of(
                            context,
                          ).featuredProducts,
                        ),
                        HomeFeedSection(
                          key: ValueKey(
                            'best-selling-$_feedRevision-${scope.addressScope}',
                          ),
                          kind: 'best-selling',
                          title: SplyzoLanguageScope.of(
                            context,
                          ).bestSellingProducts,
                        ),
                        _SectionTitle(
                          title: SplyzoLanguageScope.of(
                            context,
                          ).exploreMaterials,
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
                          _HomeRetry(
                            SplyzoLanguageScope.of(context).couldLoadMaterials,
                            _reload,
                          )
                        else if (data!.products!.isEmpty &&
                            !data.productsCapped)
                          _EmptyRow(
                            SplyzoLanguageScope.of(
                              context,
                            ).productsLivePricesAppearHere,
                            icon: Icons.inventory_2_outlined,
                          )
                        else if (data.products!.isEmpty)
                          const MoreItemsDisclosure()
                        else ...[
                          Builder(builder: (context) {
                            final scale = (MediaQuery.textScalerOf(context)
                                        .scale(12) /
                                    12)
                                .clamp(1.0, 2.5);
                            return SizedBox(
                              // Photo + 2-line name + price + 48px ADD,
                              // with the text part scaled: fixed height
                              // clipped large text / Hindi labels.
                              height: 108 + 62 * scale + 48,
                              child: ListView.separated(
                                key: const Key('explore-materials-rail'),
                                scrollDirection: Axis.horizontal,
                                itemCount: math.min(8, data.products!.length),
                                separatorBuilder: (_, __) =>
                                    const SizedBox(width: 8),
                                itemBuilder: (context, index) =>
                                    _MaterialCard(data.products![index]),
                              ),
                            );
                          }),
                          MoreItemsDisclosure(show: data.productsCapped),
                        ],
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
                padding: const EdgeInsets.symmetric(
                  vertical: 16,
                  horizontal: 6,
                ),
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
            TextButton(
              onPressed: reload,
              child: Text(SplyzoLanguageScope.of(context).tryAgain),
            ),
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
    // Roots are parentId null/empty/unknown. Keeping categories that
    // are nobody's parent would show leaves and hide the top level.
    final ids = categories
        .map((c) => field(c, 'id'))
        .where((id) => id.isNotEmpty)
        .toSet();
    final roots = categories
        .where(
          (c) =>
              field(c, 'id').isNotEmpty && !ids.contains(field(c, 'parentId')),
        )
        .toList()
      ..sort((a, b) {
        int rank(Data c) =>
            int.tryParse(field(c, 'popularOrder')) ?? 2147483647;
        final order = rank(a).compareTo(rank(b));
        if (order != 0) return order;
        return (int.tryParse(field(a, 'displayOrder')) ?? 0).compareTo(
          int.tryParse(field(b, 'displayOrder')) ?? 0,
        );
      });
    final photos = CategoryThumbnail.uniquePhotos(
      CustomerScope.of(context).api,
      roots,
    );
    if (roots.isEmpty) {
      return _EmptyRow(
        SplyzoLanguageScope.of(context).categoriesAvailableYet,
        icon: Icons.category_outlined,
      );
    }
    return LayoutBuilder(
      builder: (context, constraints) {
        final scale = MediaQuery.textScalerOf(context).scale(12) / 12;
        final columns = (constraints.maxWidth / (80 * scale)).floor().clamp(
              1,
              4,
            );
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
                          child: CategoryThumbnail(category, size: width - 8),
                        ),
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

/// Explore rail card: same sellable gate and ADD = choose nearby
/// supplier sheet as ProductCard, not a VIEW-only dead end. A product
/// that is not sellable, or is known to have no nearby supplier for the
/// chosen address, says so instead of showing a stale price.
class _MaterialCard extends StatelessWidget {
  const _MaterialCard(this.product);
  final Data product;
  @override
  Widget build(BuildContext context) {
    final strings = SplyzoLanguageScope.of(context);
    final name = field(product, 'name', strings.material);
    final sellable = productIsSellable(product);
    final noNearby = sellable &&
        productKnownNoNearby(
          product,
          hasAddress: CustomerScope.of(context).address != null,
        );
    final scale =
        (MediaQuery.textScalerOf(context).scale(12) / 12).clamp(1.0, 2.5);
    return SizedBox(
      width: 116 + 24 * scale,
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
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: 11,
                    color: SplyzoReferenceColors.navy,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(6, 3, 6, 0),
                child: Text(
                  !sellable
                      ? (productHasApprovedPhoto(product)
                          ? strings.currentlyUnavailable
                          : strings.photoPending)
                      : noNearby
                          ? strings.noNearbySupplier
                          : !hasUsablePrice(product['fromPrice'])
                              ? strings.priceAfterAddress
                              : '${priceIsFrom(product) ? strings.from : ''}${price(product['fromPrice'], strings)}',
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: sellable && !noNearby
                        ? SplyzoReferenceColors.navy
                        : SplyzoReferenceColors.secondary,
                    fontSize: 12,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ),
              if (sellable)
                Semantics(
                  button: true,
                  label: '${strings.add} $name',
                  child: InkWell(
                    key: ValueKey('explore-add-${product['id']}'),
                    onTap: () => showAddSupplierSheet(context, product),
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(minHeight: 48),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 6),
                        child: Row(
                          children: [
                            Expanded(
                              child: Text(
                                strings.add,
                                style: const TextStyle(
                                  fontSize: 13,
                                  color: SplyzoReferenceColors.orange,
                                  fontWeight: FontWeight.w800,
                                ),
                              ),
                            ),
                            const Icon(
                              Icons.add_circle_rounded,
                              size: 22,
                              color: SplyzoReferenceColors.orange,
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                )
              else
                const SizedBox(height: 48),
            ],
          ),
        ),
      ),
    );
  }
}
