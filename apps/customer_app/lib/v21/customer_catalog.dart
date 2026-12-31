import 'dart:async';

import 'package:flutter/material.dart';
import 'package:splyzo_ui/splyzo_ui.dart';
import 'customer_api.dart';
import 'customer_design.dart';
import 'customer_return_terms.dart';
import 'customer_checkout.dart';
import 'customer_workspace.dart';
import 'customer_sourcing.dart';

IconData materialIcon(String name) {
  final n = name.toLowerCase();
  if (n.contains('plumbing') || n.contains('pipe')) {
    return Icons.plumbing_rounded;
  }
  if (n.contains('waterproof')) return Icons.water_drop_outlined;
  if (n.contains('electrical')) return Icons.electrical_services_outlined;
  if (n.contains('hardware')) return Icons.handyman_outlined;
  if (n.contains('ready-mix')) return Icons.foundation_outlined;
  return n.contains('cement')
      ? Icons.foundation_outlined
      : n.contains('steel')
          ? Icons.view_week_outlined
          : n.contains('brick')
              ? Icons.grid_view_rounded
              : n.contains('sand')
                  ? Icons.landscape_outlined
                  : n.contains('paint')
                      ? Icons.format_paint_outlined
                      : Icons.category_outlined;
}

class CustomerHome extends StatefulWidget {
  const CustomerHome({super.key, this.categoriesOnly = false});
  final bool categoriesOnly;
  @override
  State<CustomerHome> createState() => _CustomerHomeState();
}

class _CustomerHomeState extends State<CustomerHome> {
  String? category;
  String search = '';
  int _refreshTick = 0;
  final query = TextEditingController();
  @override
  void dispose() {
    query.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (widget.categoriesOnly) return const CustomerCategoryBrowser();
    final s = CustomerScope.of(context);
    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 1040),
        child: Column(
          children: [
            if (!widget.categoriesOnly)
              Padding(
                padding: const EdgeInsets.fromLTRB(22, 14, 16, 16),
                child: Row(
                  children: [
                    Container(
                      width: 43,
                      height: 43,
                      decoration: BoxDecoration(
                        color: ink,
                        borderRadius: BorderRadius.circular(14),
                      ),
                      child: const Icon(
                        Icons.apartment_rounded,
                        color: Colors.white,
                      ),
                    ),
                    const SizedBox(width: 10),
                    const Text(
                      'splyzo',
                      style: TextStyle(
                        fontFamily: 'packages/kraveo_ui/Bricolage',
                        fontSize: 29,
                        fontWeight: FontWeight.w800,
                        letterSpacing: -1.3,
                      ),
                    ),
                    const Spacer(),
                    NotificationBellButton(
                      onPressed: () => push(context, const NotificationsPage()),
                    ),
                  ],
                ),
              ),
            if (!widget.categoriesOnly)
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 22),
                child: InkWell(
                  borderRadius: BorderRadius.circular(14),
                  onTap: () => push(context, const AddressesPage()),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(vertical: 6),
                    child: Row(
                      children: [
                        const Icon(
                          Icons.location_on_outlined,
                          size: 19,
                          color: accent,
                        ),
                        const SizedBox(width: 7),
                        Expanded(
                          child: Text(
                            s.address == null
                                ? SplyzoLanguageScope.of(
                                    context,
                                  ).chooseDeliverySite
                                : '${field(s.address!, 'label')} · ${field(s.address!, 'locality')}',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                        const Icon(Icons.keyboard_arrow_down, size: 18),
                      ],
                    ),
                  ),
                ),
              ),
            Padding(
              padding: const EdgeInsets.fromLTRB(22, 12, 22, 8),
              child: TextField(
                controller: query,
                textInputAction: TextInputAction.search,
                onSubmitted: (v) => setState(() => search = v.trim()),
                decoration: InputDecoration(
                  hintText: SplyzoLanguageScope.of(context).searchMaterials,
                  prefixIcon: const Icon(Icons.search_rounded),
                  suffixIcon: IconButton(
                    tooltip: SplyzoLanguageScope.of(context).clearSearch,
                    onPressed: () {
                      query.clear();
                      setState(() => search = '');
                    },
                    icon: const Icon(Icons.close, size: 18),
                  ),
                ),
              ),
            ),
            Expanded(
              // Per-section loading: categories and products load (and
              // fail) independently. One endpoint being down or slow
              // must never blank the other section or look like an
              // empty catalog.
              child: RefreshIndicator(
                onRefresh: () async {
                  setState(() => _refreshTick++);
                  await Future<void>.delayed(
                    const Duration(milliseconds: 300),
                  );
                },
                child: ListView(
                  padding: const EdgeInsets.fromLTRB(22, 10, 22, 30),
                  physics: const AlwaysScrollableScrollPhysics(),
                  children: [
                    if (!widget.categoriesOnly &&
                        search.isEmpty &&
                        category == null) ...[
                      ClipRRect(
                        borderRadius: BorderRadius.circular(25),
                        child: Container(
                          color: ink,
                          child: Stack(
                            children: [
                              Positioned(
                                right: 0,
                                top: 0,
                                bottom: 0,
                                width: MediaQuery.sizeOf(context).width < 370
                                    ? 120
                                    : 165,
                                child: Image.asset(
                                  'assets/images/construction_hero_banner.jpg',
                                  fit: BoxFit.cover,
                                ),
                              ),
                              Positioned.fill(
                                child: DecoratedBox(
                                  decoration: BoxDecoration(
                                    gradient: LinearGradient(
                                      colors: [
                                        ink,
                                        ink.withValues(alpha: .94),
                                        ink.withValues(alpha: .08),
                                      ],
                                      stops: const [0, .48, 1],
                                    ),
                                  ),
                                ),
                              ),
                              Padding(
                                padding: const EdgeInsets.all(20),
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      SplyzoLanguageScope.of(
                                        context,
                                      ).heroEyebrow.toUpperCase(),
                                      style: const TextStyle(
                                        color: SplyzoColors.accentSoft,
                                        fontSize: 11,
                                        fontWeight: FontWeight.w800,
                                        letterSpacing: 1.2,
                                      ),
                                    ),
                                    const SizedBox(height: 13),
                                    Text(
                                      SplyzoLanguageScope.of(
                                        context,
                                      ).heroTitle,
                                      style: const TextStyle(
                                        fontFamily:
                                            'packages/kraveo_ui/Bricolage',
                                        fontSize: 29,
                                        fontWeight: FontWeight.w700,
                                        height: 1.12,
                                        color: Colors.white,
                                      ),
                                    ),
                                    const SizedBox(height: 12),
                                    Text(
                                      SplyzoLanguageScope.of(
                                        context,
                                      ).heroBody,
                                      style: const TextStyle(
                                        color: SplyzoColors.accentSoft,
                                        fontSize: 12,
                                        height: 1.7,
                                      ),
                                    ),
                                    const SizedBox(height: 17),
                                    FilledButton(
                                      style: FilledButton.styleFrom(
                                        backgroundColor: accent,
                                        foregroundColor: ink,
                                        minimumSize: const Size(0, 42),
                                      ),
                                      onPressed: () =>
                                          push(context, const RfqsPage()),
                                      child: Text(
                                        '${SplyzoLanguageScope.of(context).bulkQuote}  ↗',
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                      const SizedBox(height: 16),
                      Wrap(
                        spacing: 7,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          const Icon(
                            Icons.fact_check_outlined,
                            color: green,
                            size: 17,
                          ),
                          Text(
                            SplyzoLanguageScope.of(context).heroTrust,
                            style: const TextStyle(
                              fontSize: 12,
                              color: muted,
                            ),
                          ),
                        ],
                      ),
                    ],
                    Section(
                      widget.categoriesOnly
                          ? SplyzoLanguageScope.of(context).categories
                          : SplyzoLanguageScope.of(context).shopByCategory,
                      action: widget.categoriesOnly
                          ? null
                          : SplyzoLanguageScope.of(context).seeAll,
                      onTap: () => push(
                        context,
                        Scaffold(
                          appBar: AppBar(
                            title: Text(
                              SplyzoLanguageScope.of(context).categories2,
                            ),
                          ),
                          body: const SafeArea(
                            child: CustomerHome(categoriesOnly: true),
                          ),
                        ),
                      ),
                    ),
                    RemotePage<List<Data>>(
                      key: ValueKey('home-categories-$_refreshTick'),
                      embedded: true,
                      embeddedTitle: SplyzoLanguageScope.of(context).categories,
                      load: s.api.categories,
                      builder: (categories, reload) => Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          if (categories.isEmpty)
                            Text(
                              SplyzoLanguageScope.of(context)
                                  .categoriesAppearCatalogPublished,
                              style: const TextStyle(color: muted),
                            ),
                          CategoryGrid(
                            categories: categories,
                            selected: category,
                            horizontal: true,
                            onChanged: (value) =>
                                setState(() => category = value),
                          ),
                        ],
                      ),
                    ),
                    Section(
                      search.isNotEmpty
                          ? SplyzoLanguageScope.of(
                              context,
                            ).resultsLine(search)
                          : SplyzoLanguageScope.of(context).exploreMaterials,
                      action: category != null
                          ? SplyzoLanguageScope.of(context).clearFilter
                          : null,
                      onTap: () => setState(() => category = null),
                    ),
                    RemotePage<CustomerPage>(
                      key: ValueKey(
                        'home-products-$_refreshTick|$category|$search|${s.addressScope}',
                      ),
                      embedded: true,
                      embeddedTitle:
                          SplyzoLanguageScope.of(context).exploreMaterials,
                      load: () => s.api.products(
                        category: category,
                        search: search,
                        addressId: s.address?['id']?.toString(),
                      ),
                      builder: (page, reload) => Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          ProductGrid(
                            products: page.items,
                            // Honest empty state: unfiltered empty means
                            // nothing is published/available yet, not
                            // that the customer's search was wrong.
                            empty: page.capped
                                ? SplyzoLanguageScope.of(context)
                                    .moreMaterialsExistBeyondList
                                : (search.isNotEmpty || category != null)
                                    ? SplyzoLanguageScope.of(context)
                                        .noMaterialsFoundTryAnotherCategory
                                    : '${SplyzoLanguageScope.of(context).noMaterialsAvailableRightNow} ${SplyzoLanguageScope.of(context).checkAgainLater}',
                          ),
                          MoreItemsDisclosure(show: page.capped),
                          if (page.nextCursor != null)
                            Padding(
                              padding: const EdgeInsets.only(top: 16),
                              child: OutlinedButton(
                                onPressed: () => push(
                                  context,
                                  CatalogPage(
                                      category: category, search: search),
                                ),
                                child: Text(
                                  SplyzoLanguageScope.of(context)
                                      .viewMoreMaterials,
                                ),
                              ),
                            ),
                        ],
                      ),
                    ),
                    if (!widget.categoriesOnly &&
                        search.isEmpty &&
                        category == null) ...[
                      Section(
                        SplyzoLanguageScope.of(context).materialPartners,
                      ),
                      const SupplierStrip(),
                    ],
                    const SizedBox(height: 24),
                    Panel(
                      color: SplyzoColors.mintSoft,
                      child: Row(
                        children: [
                          const Icon(
                            Icons.support_agent_rounded,
                            size: 30,
                            color: ink,
                          ),
                          const SizedBox(width: 14),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  SplyzoLanguageScope.of(
                                    context,
                                  ).littleHelpBigBuild,
                                  style: const TextStyle(
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                                const SizedBox(height: 5),
                                Text(
                                  SplyzoLanguageScope.of(
                                    context,
                                  ).questionsAboutOrderMaterial,
                                  style: const TextStyle(
                                    fontSize: 11,
                                    color: muted,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          IconButton(
                            tooltip: SplyzoLanguageScope.of(
                              context,
                            ).getSupport,
                            onPressed: () => push(context, const SupportPage()),
                            icon: const Icon(Icons.arrow_forward_rounded),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

// Older staging imports use several slugs for the same shopping department.
String categoryDepartment(SplyzoStrings strings, Data category) {
  final name = field(category, 'name');
  final slug = field(category, 'slug');
  if (slug.contains('steel')) return strings.steelAndRebar;
  if (slug.startsWith('plumbing')) return strings.plumbingDepartment;
  if (slug.startsWith('paints')) return strings.paintAndFinishes;
  return switch (slug) {
    'cement-concrete' => strings.cementDepartment,
    'ready-mix-concrete' => strings.readyMixConcreteDepartment,
    _ => name,
  };
}

// Use reviewed server photos when available, and bundled material photographs
// for older catalog responses. Category navigation never depends on products.
class CategoryThumbnail extends StatelessWidget {
  const CategoryThumbnail(this.category, {super.key, required this.size});
  final Data category;
  final double size;

  /// Match the reviewed catalog taxonomy, not broad words such as "block"
  /// (which could mean a plywood board or an electrical terminal block).
  static String assetFor(Data category) {
    if (category['_hideCategoryFallback'] == true) return '';
    if (category.isEmpty) return 'all.webp';
    const bySlug = {
      'cement-concrete': 'cement.webp',
      'steel-tmt-bars': 'steel.webp',
      'bricks-blocks': 'bricks.webp',
      'sand-aggregates': 'sand.webp',
      'plumbing-pipes': 'pipes.webp',
      'electrical-wiring': 'electrical.webp',
      'paints-finishes': 'paint.webp',
      'tools-hardware': 'tools.webp',
      'waterproofing': 'waterproofing.png',
      'ready-mix-concrete': 'concrete.webp',
      'qa-building-materials': 'group-building',
      'building-materials': 'group-building',
      'qa-plumbing-electrical': 'group-services',
      'plumbing-electrical': 'group-services',
      'qa-finishing-hardware': 'group-finishes',
      'finishing-hardware': 'group-finishes',
    };
    final slug = field(category, 'slug').toLowerCase().trim();
    final name = field(category, 'name').toLowerCase().trim();
    const byName = {
      'cement & concrete': 'cement-concrete',
      'cement': 'cement-concrete',
      'steel & tmt bars': 'steel-tmt-bars',
      'steel & tmt': 'steel-tmt-bars',
      'bricks & blocks': 'bricks-blocks',
      'sand & aggregates': 'sand-aggregates',
      'plumbing & pipes': 'plumbing-pipes',
      'electrical & wiring': 'electrical-wiring',
      'paints & finishes': 'paints-finishes',
      'tools & hardware': 'tools-hardware',
      'waterproofing': 'waterproofing',
      'ready-mix concrete': 'ready-mix-concrete',
      'ready mix concrete': 'ready-mix-concrete',
      'building materials': 'building-materials',
      'plumbing & electrical': 'plumbing-electrical',
      'finishing & hardware': 'finishing-hardware',
    };
    return bySlug[slug] ?? bySlug[byName[name]] ?? '';
  }

  /// Suppress duplicated supplied URLs and bundled fallbacks in a collection.
  /// An unknown or duplicate photo is a truthful missing-photo state, not
  /// an unrelated material. Copies are presentation-only.
  static List<Data> uniquePhotos(CustomerApi api, Iterable<Data> categories) {
    final remote = <String>{};
    final bundled = <String>{};
    return [
      for (final category in categories)
        (() {
          final copy = <String, dynamic>{...category};
          final uri =
              api.imageUri(category['imageUrl']?.toString())?.toString();
          if (uri != null && !remote.add(uri)) copy.remove('imageUrl');
          final asset = assetFor(category);
          if (asset.isNotEmpty && !bundled.add(asset)) {
            copy['_hideCategoryFallback'] = true;
          }
          return copy;
        })(),
    ];
  }

  Widget _photo(String asset) => Image.asset(
        'assets/images/categories/$asset',
        fit: BoxFit.contain,
        filterQuality: FilterQuality.high,
        excludeFromSemantics: true,
      );

  Widget? _groupPhoto(String asset) {
    final photos = switch (asset) {
      'all.webp' => ['cement.webp', 'steel.webp', 'pipes.webp', 'paint.webp'],
      'group-building' => [
          'concrete.webp',
          'bricks.webp',
          'steel.webp',
          'sand.webp',
        ],
      'group-services' => ['pipes.webp', 'electrical.webp'],
      'group-finishes' => ['paint.webp', 'tools.webp', 'waterproofing.png'],
      _ => <String>[],
    };
    if (photos.isEmpty) return null;
    // Distinct photographic compositions for groups; individual categories
    // retain their single material photo.
    return SizedBox.expand(
      child: Column(
        children: [
          Expanded(
            child: Row(
              children: [
                for (final photo in photos.take(2))
                  Expanded(
                    child: Padding(
                      padding: const EdgeInsets.all(2),
                      child: _photo(photo),
                    ),
                  ),
              ],
            ),
          ),
          if (photos.length > 2)
            Expanded(
              child: Row(
                children: [
                  for (final photo in photos.skip(2))
                    Expanded(
                      child: Padding(
                        padding: const EdgeInsets.all(2),
                        child: _photo(photo),
                      ),
                    ),
                ],
              ),
            ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final uri = CustomerScope.of(
      context,
    ).api.imageUri(category['imageUrl']?.toString());
    final asset = assetFor(category);
    final missingPhoto = Center(
      child: Padding(
        padding: const EdgeInsets.all(4),
        child: Text(
          SplyzoLanguageScope.of(context).photoPending,
          textAlign: TextAlign.center,
          style: const TextStyle(color: muted, fontSize: 10),
        ),
      ),
    );
    final fallback = asset.isEmpty
        ? missingPhoto
        : _groupPhoto(asset) ??
            Image.asset(
              'assets/images/categories/$asset',
              key: ValueKey('category-photo-$asset'),
              fit: BoxFit.contain,
              filterQuality: FilterQuality.high,
              excludeFromSemantics: true,
              errorBuilder: (_, __, ___) => missingPhoto,
            );
    return SizedBox(
      width: size,
      height: size,
      child: ClipRRect(
        borderRadius: BorderRadius.circular(10),
        child: ColoredBox(
          color: Colors.white,
          child: uri == null
              ? fallback
              : Image.network(
                  uri.toString(),
                  fit: BoxFit.contain,
                  excludeFromSemantics: true,
                  frameBuilder: (context, child, frame, synchronous) =>
                      synchronous || frame != null ? child : fallback,
                  errorBuilder: (_, __, ___) => fallback,
                ),
        ),
      ),
    );
  }
}

// Preview a real material offered by this supplier, not an invented shop logo.
// Failure or missing photos never blocks supplier browsing.
class SupplierMaterialThumbnail extends StatefulWidget {
  const SupplierMaterialThumbnail(
    this.supplier, {
    super.key,
    this.category,
    this.size = 68,
  });
  final Data supplier;
  final String? category;
  final double size;

  @override
  State<SupplierMaterialThumbnail> createState() =>
      _SupplierMaterialThumbnailState();
}

class _SupplierMaterialThumbnailState extends State<SupplierMaterialThumbnail> {
  CustomerApi? _api;
  String? _key;
  Future<Data?>? _photo;

  Future<Data?> _load(CustomerApi api, String supplier) async {
    if (supplier.isEmpty) return null;
    try {
      final page = await api.products(
        supplier: supplier,
        category: widget.category,
      );
      for (final product in page.items) {
        // Gallery only: a legacy imageUrl with no gallery images is
        // not photo proof and must not become the supplier preview.
        final path = galleryCoverPath(product);
        if (api.imageUri(path) != null) {
          return {...product, 'imageUrl': path};
        }
      }
    } catch (_) {
      // A preview is optional; supplier access and status remain independent.
    }
    return null;
  }

  @override
  Widget build(BuildContext context) {
    final scope = CustomerScope.of(context);
    final supplier = field(widget.supplier, 'id');
    final key = '${scope.epoch}|$supplier|${widget.category}';
    if (_api != scope.api || _key != key) {
      _api = scope.api;
      _key = key;
      _photo = _load(scope.api, supplier);
    }
    return SizedBox(
      width: widget.size,
      height: widget.size,
      child: FutureBuilder<Data?>(
        key: ValueKey(key),
        future: _photo,
        builder: (context, snapshot) => CategoryThumbnail(
          snapshot.data ?? const <String, dynamic>{},
          size: widget.size,
        ),
      ),
    );
  }
}

// The directory is built entirely from the published category tree. Flat
// legacy catalogs remain browsable without inventing parent categories.
class CategoryDirectory extends StatelessWidget {
  const CategoryDirectory({
    super.key,
    required this.categories,
    required this.onSelect,
  });
  final List<Data> categories;
  final ValueChanged<String> onSelect;

  @override
  Widget build(BuildContext context) {
    final ids = categories.map((c) => field(c, 'id')).toSet();
    final roots =
        categories.where((c) => !ids.contains(c['parentId'])).toList();
    final groups = <(String, List<Data>, String?)>[];
    final flat = <Data>[];
    List<Data> descendants(Data root, Set<String> seen) {
      final result = <Data>[];
      for (final child in categories.where(
        (c) => c['parentId'] == root['id'],
      )) {
        if (!seen.add(field(child, 'id'))) continue;
        result.add(child);
        result.addAll(descendants(child, seen));
      }
      return result;
    }

    for (final root in roots) {
      final children = descendants(root, {field(root, 'id')});
      if (children.isEmpty) {
        flat.add(root);
      } else {
        groups.add((field(root, 'name'), children, field(root, 'id')));
      }
    }
    if (flat.isNotEmpty) {
      groups.add((SplyzoLanguageScope.of(context).shopByCategory, flat, null));
    }
    final photos = {
      for (final photo in CategoryThumbnail.uniquePhotos(
        CustomerScope.of(context).api,
        groups.expand((g) => g.$2),
      ))
        field(photo, 'id'): photo,
    };

    return ListView(
      key: const PageStorageKey('customer-category-directory'),
      physics: const AlwaysScrollableScrollPhysics(),
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 24),
      children: [
        if (groups.isEmpty)
          EmptyState(
            SplyzoLanguageScope.of(context).categoriesAvailableYet,
            SplyzoLanguageScope.of(context).publishedCategoriesAppearHere,
          ),
        for (final group in groups) ...[
          Section(
            group.$1,
            padding: EdgeInsets.only(
              top: group == groups.first ? 4 : 16,
              bottom: 8,
            ),
            action: group.$3 == null
                ? null
                : SplyzoLanguageScope.of(context).seeAll,
            onTap: () {
              if (group.$3 != null) onSelect(group.$3!);
            },
          ),
          LayoutBuilder(
            builder: (context, constraints) {
              final scale = MediaQuery.textScalerOf(context).scale(12) / 12;
              final columns =
                  (constraints.maxWidth / (74 * scale)).floor().clamp(1, 4);
              const gap = 8.0;
              final width =
                  (constraints.maxWidth - (columns - 1) * gap) / columns;
              return Wrap(
                spacing: gap,
                runSpacing: 14,
                children: [
                  for (final category in group.$2)
                    SizedBox(
                      width: width,
                      child: Material(
                        color: Colors.white,
                        borderRadius: BorderRadius.circular(12),
                        child: InkWell(
                          key: ValueKey('category-directory-${category['id']}'),
                          onTap: () => onSelect(field(category, 'id')),
                          borderRadius: BorderRadius.circular(12),
                          child: Column(
                            children: [
                              Container(
                                padding: const EdgeInsets.all(4),
                                decoration: BoxDecoration(
                                  border: Border.all(color: line),
                                  borderRadius: BorderRadius.circular(12),
                                ),
                                child: CategoryThumbnail(
                                  photos[field(category, 'id')] ?? category,
                                  size: width - 8,
                                ),
                              ),
                              const SizedBox(height: 6),
                              Text(
                                field(category, 'name'),
                                textAlign: TextAlign.center,
                                style: const TextStyle(
                                  fontSize: 12,
                                  fontWeight: FontWeight.w600,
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
          ),
        ],
      ],
    );
  }
}

Widget _categoryTransition(
  BuildContext context,
  Widget child, {
  required bool directory,
}) {
  return AnimatedSwitcher(
    duration: MediaQuery.disableAnimationsOf(context)
        ? Duration.zero
        : const Duration(milliseconds: 220),
    transitionBuilder: (child, animation) =>
        FadeTransition(opacity: animation, child: child),
    child: KeyedSubtree(key: ValueKey(directory), child: child),
  );
}

class _CategoryModeSelector extends StatelessWidget {
  const _CategoryModeSelector({required this.nearby, required this.onChanged});
  final bool nearby;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) {
    final duration = MediaQuery.disableAnimationsOf(context)
        ? Duration.zero
        : const Duration(milliseconds: 240);
    Widget option(bool value, String label) {
      final selected = nearby == value;
      return Expanded(
        child: Semantics(
          selected: selected,
          button: true,
          child: InkWell(
            borderRadius: BorderRadius.circular(28),
            onTap: () => onChanged(value),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 12),
              child: AnimatedDefaultTextStyle(
                duration: duration,
                style: TextStyle(
                  color: selected ? Colors.white : ink,
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                ),
                child: Text(label, textAlign: TextAlign.center),
              ),
            ),
          ),
        ),
      );
    }

    return Material(
      color: SplyzoColors.mintSoft,
      borderRadius: BorderRadius.circular(32),
      child: Padding(
        padding: const EdgeInsets.all(4),
        child: Stack(
          children: [
            Positioned.fill(
              child: AnimatedAlign(
                alignment:
                    nearby ? Alignment.centerRight : Alignment.centerLeft,
                duration: duration,
                curve: Curves.easeInOutCubic,
                child: FractionallySizedBox(
                  widthFactor: 0.5,
                  heightFactor: 1,
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      color: ink,
                      borderRadius: BorderRadius.circular(28),
                    ),
                  ),
                ),
              ),
            ),
            Row(
              children: [
                option(false, SplyzoLanguageScope.of(context).allCategories),
                option(true, SplyzoLanguageScope.of(context).nearbySuppliers),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class CustomerCategoryBrowser extends StatefulWidget {
  const CustomerCategoryBrowser({super.key, this.onExit});

  /// Provided only when the browser is embedded in the bottom navigation.
  /// A pushed browser instead lets the Navigator pop its route.
  final VoidCallback? onExit;

  @override
  State<CustomerCategoryBrowser> createState() =>
      _CustomerCategoryBrowserState();
}

class _CustomerCategoryBrowserState extends State<CustomerCategoryBrowser> {
  String? category;
  String search = '';
  bool showNearby = false, openedNearby = false;
  bool allMaterialsSelected = false;
  final query = TextEditingController();
  final _directoryStorage = PageStorageBucket();

  @override
  void dispose() {
    query.dispose();
    super.dispose();
  }

  bool get _showingResults =>
      category != null || allMaterialsSelected || search.isNotEmpty;

  void _backToDirectory() {
    FocusScope.of(context).unfocus();
    setState(() {
      category = null;
      allMaterialsSelected = false;
      search = '';
      query.clear();
    });
  }

  void _handleBack() {
    if (showNearby) {
      setState(() => showNearby = false);
    } else if (_showingResults) {
      _backToDirectory();
    } else {
      widget.onExit?.call();
    }
  }

  @override
  Widget build(BuildContext context) {
    return PopScope<Object?>(
      canPop: widget.onExit == null && !showNearby && !_showingResults,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _handleBack();
      },
      child: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 8, 12, 0),
            child: _CategoryModeSelector(
              nearby: showNearby,
              onChanged: (value) => setState(() {
                showNearby = value;
                if (value) openedNearby = true;
              }),
            ),
          ),
          Expanded(
            child: IndexedStack(
              index: showNearby ? 1 : 0,
              children: [
                _categories(context),
                if (openedNearby)
                  const NearbySupplierBrowser()
                else
                  const SizedBox.shrink(),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _categories(BuildContext context) {
    final scope = CustomerScope.of(context);
    final api = scope.api;
    return Column(
      children: [
        if (_showingResults)
          Align(
            alignment: Alignment.centerLeft,
            child: TextButton.icon(
              key: const Key('category-directory-back'),
              onPressed: _backToDirectory,
              icon: const Icon(Icons.arrow_back_rounded, size: 18),
              label: Text(SplyzoLanguageScope.of(context).categories3),
            ),
          ),
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 8, 12, 4),
          child: TextField(
            controller: query,
            textInputAction: TextInputAction.search,
            onSubmitted: (value) => setState(() => search = value.trim()),
            decoration: InputDecoration(
              hintText: SplyzoLanguageScope.of(context).searchMaterials,
              prefixIcon: const Icon(Icons.search),
              suffixIcon: IconButton(
                tooltip: SplyzoLanguageScope.of(context).clearSearch,
                onPressed: () {
                  query.clear();
                  setState(() => search = '');
                },
                icon: const Icon(Icons.close),
              ),
            ),
          ),
        ),
        Expanded(
          child: RemotePage<List<Data>>(
            key: ValueKey(scope.epoch),
            load: api.categories,
            pullToRefresh: false,
            retainDuringRefresh: true,
            builder: (categories, reload) {
              final active =
                  categories.any((c) => c['id'] == category) ? category : null;
              final valid =
                  categories.where((c) => field(c, 'id').isNotEmpty).toList();
              final ordered = <Data>[];
              final seen = <String>{};
              void addChildren(String? parent) {
                for (final c in valid.where((c) => c['parentId'] == parent)) {
                  if (!seen.add(field(c, 'id'))) continue;
                  ordered.add(c);
                  addChildren(field(c, 'id'));
                }
              }

              addChildren(null);
              for (final c in valid) {
                if (seen.add(field(c, 'id'))) ordered.add(c);
              }

              if (active == null && !allMaterialsSelected && search.isEmpty) {
                return _categoryTransition(
                  context,
                  RefreshIndicator(
                    onRefresh: reload,
                    child: PageStorage(
                      bucket: _directoryStorage,
                      child: CategoryDirectory(
                        categories: ordered,
                        onSelect: (id) => setState(() {
                          category = id;
                          allMaterialsSelected = false;
                        }),
                      ),
                    ),
                  ),
                  directory: true,
                );
              }
              final byId = {for (final c in ordered) field(c, 'id'): c};
              String rootOf(String id) {
                final visited = <String>{};
                var current = id;
                while (visited.add(current)) {
                  final parent = byId[current]?['parentId']?.toString();
                  if (parent == null || !byId.containsKey(parent)) break;
                  current = parent;
                }
                return current;
              }

              final root = active == null ? null : rootOf(active);
              final grouped =
                  root != null && ordered.any((c) => c['parentId'] == root);
              final parentIds = ordered
                  .map((c) => c['parentId']?.toString())
                  .whereType<String>()
                  .toSet();
              final rail = CategoryThumbnail.uniquePhotos(
                api,
                ordered.where(
                  (c) =>
                      !parentIds.contains(field(c, 'id')) &&
                      (!grouped || rootOf(field(c, 'id')) == root),
                ),
              );

              Widget categoryTile(String? id, Data data) {
                final name = field(
                  data,
                  'name',
                  SplyzoLanguageScope.of(context).materials2,
                );
                final selected =
                    id == null ? allMaterialsSelected : active == id;
                return Semantics(
                  selected: selected,
                  button: true,
                  child: Material(
                    color: selected ? SplyzoColors.mintSoft : paper,
                    shape: Border(
                      left: BorderSide(
                        color: selected ? accent : Colors.transparent,
                        width: 3,
                      ),
                    ),
                    child: InkWell(
                      key: ValueKey('category-rail-${id ?? 'all'}'),
                      onTap: () => setState(() {
                        category = id;
                        allMaterialsSelected = id == null;
                      }),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 5,
                          vertical: 10,
                        ),
                        child: Column(
                          children: [
                            CategoryThumbnail(data, size: 62),
                            const SizedBox(height: 5),
                            Text(
                              name,
                              textAlign: TextAlign.center,
                              style: TextStyle(
                                fontSize: 12,
                                fontWeight: selected
                                    ? FontWeight.w800
                                    : FontWeight.w500,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                );
              }

              return _categoryTransition(
                context,
                Row(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    SizedBox(
                      width: 86,
                      child: ListView(
                        key: const Key('customer-category-rail'),
                        children: [
                          if (!grouped)
                            categoryTile(null, <String, dynamic>{})
                          else
                            Padding(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 4,
                                vertical: 6,
                              ),
                              child: TextButton(
                                key: const Key('category-group-all'),
                                style: TextButton.styleFrom(
                                  padding: const EdgeInsets.symmetric(
                                    vertical: 10,
                                    horizontal: 2,
                                  ),
                                  backgroundColor: active == root
                                      ? SplyzoColors.mintSoft
                                      : null,
                                ),
                                onPressed: () => setState(() {
                                  category = root;
                                  allMaterialsSelected = false;
                                }),
                                child: Text(
                                  SplyzoLanguageScope.of(context).group,
                                  textAlign: TextAlign.center,
                                  style: const TextStyle(fontSize: 11),
                                ),
                              ),
                            ),
                          for (final c in rail) categoryTile(field(c, 'id'), c),
                        ],
                      ),
                    ),
                    const VerticalDivider(width: 1),
                    Expanded(
                      child: RemotePage<CustomerPage>(
                        key: ValueKey('${scope.addressScope}|$active|$search'),
                        load: () => api.products(
                          category: active,
                          search: search,
                          addressId: scope.address?['id']?.toString(),
                        ),
                        retainDuringRefresh: true,
                        refreshAlongside: reload,
                        builder: (page, reload) => ListView(
                          key: const Key('customer-category-products'),
                          padding: const EdgeInsets.all(8),
                          physics: const AlwaysScrollableScrollPhysics(),
                          children: [
                            ProductGrid(
                              products: page.items,
                              empty: page.capped
                                  ? SplyzoLanguageScope.of(context)
                                      .moreMaterialsExistBeyondList
                                  : SplyzoLanguageScope.of(context)
                                      .noMaterialsMatchSearch,
                              compact: true,
                            ),
                            MoreItemsDisclosure(show: page.capped),
                            if (page.nextCursor != null)
                              OutlinedButton(
                                onPressed: () => push(
                                  context,
                                  CatalogPage(category: active, search: search),
                                ),
                                child: Text(
                                  SplyzoLanguageScope.of(
                                    context,
                                  ).seeMoreMaterials,
                                ),
                              ),
                            if (page.nextCursor == null && !page.capped)
                              Padding(
                                padding: const EdgeInsets.only(
                                  top: 16,
                                  bottom: 12,
                                ),
                                child: Panel(
                                  padding: 12,
                                  child: Column(
                                    children: [
                                      Text(
                                        SplyzoLanguageScope.of(
                                          context,
                                        ).tFindMaterial,
                                        style: Theme.of(
                                          context,
                                        ).textTheme.titleMedium,
                                        textAlign: TextAlign.center,
                                      ),
                                      const SizedBox(height: 8),
                                      Text(
                                        SplyzoLanguageScope.of(
                                          context,
                                        ).tellWhatNeed,
                                        textAlign: TextAlign.center,
                                        style: const TextStyle(color: muted),
                                      ),
                                      const SizedBox(height: 12),
                                      ActionButton(
                                        SplyzoLanguageScope.of(
                                          context,
                                        ).suggestProduct,
                                        () async => push(
                                          context,
                                          const SuggestProductPage(),
                                        ),
                                        tonal: true,
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                          ],
                        ),
                      ),
                    ),
                  ],
                ),
                directory: false,
              );
            },
          ),
        ),
      ],
    );
  }
}

class NearbySupplierCard extends StatelessWidget {
  const NearbySupplierCard(this.supplier, {super.key, this.category});
  final Data supplier;
  final String? category;

  @override
  Widget build(BuildContext context) {
    final name = field(
      supplier,
      'displayName',
      SplyzoLanguageScope.of(context).supplierLabel,
    );
    final strings = SplyzoLanguageScope.of(context);
    final store = strings.storeStatusLabel('${supplier['storeStatus'] ?? ''}');
    final stock =
        strings.supplierStockStatusLabel('${supplier['stockStatus'] ?? ''}');
    final opening = DateTime.tryParse(field(supplier, 'nextOpening'));
    final ist = opening?.toUtc().add(const Duration(hours: 5, minutes: 30));
    final localizations = MaterialLocalizations.of(context);
    final opens = ist == null
        ? null
        : '${localizations.formatMediumDate(ist)}, ${localizations.formatTimeOfDay(TimeOfDay.fromDateTime(ist))} IST';
    return Card(
      color: paper,
      shape: RoundedRectangleBorder(
        side: const BorderSide(color: line),
        borderRadius: BorderRadius.circular(16),
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: () => push(
          context,
          CatalogPage(
            supplier: field(supplier, 'id'),
            supplierName: name,
            category: category,
          ),
        ),
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              SupplierMaterialThumbnail(supplier, category: category),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(name, style: Theme.of(context).textTheme.titleMedium),
                    const SizedBox(height: 4),
                    Text(
                      store,
                      style: TextStyle(
                        color:
                            supplier['storeStatus'] == 'OPEN' ? green : muted,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    if (opens != null && supplier['storeStatus'] == 'CLOSED')
                      Text(SplyzoLanguageScope.of(context).opensLine(opens)),
                    Text(stock),
                    Text(
                      supplier['deliveryMode'] == 'FREIGHT_QUOTE'
                          ? SplyzoLanguageScope.of(
                              context,
                            ).deliveryPriceNeedsQuote
                          : SplyzoLanguageScope.of(context).deliversArea,
                      style: const TextStyle(color: muted, fontSize: 12),
                    ),
                  ],
                ),
              ),
              const Icon(Icons.chevron_right_rounded, color: ink),
            ],
          ),
        ),
      ),
    );
  }
}

class NearbySupplierBrowser extends StatefulWidget {
  const NearbySupplierBrowser({super.key});

  @override
  State<NearbySupplierBrowser> createState() => _NearbySupplierBrowserState();
}

class _NearbySupplierBrowserState extends State<NearbySupplierBrowser> {
  final query = TextEditingController();
  String search = '';
  String? category, cursor;
  final previous = <String?>[];
  String? locationKey;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final scope = CustomerScope.of(context);
    final key = scope.addressScope;
    if (locationKey != key) {
      locationKey = key;
      cursor = null;
      previous.clear();
    }
  }

  @override
  void dispose() {
    query.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final scope = CustomerScope.of(context);
    final addressId = scope.address?['id']?.toString();
    if (addressId == null || !scope.signedIn) {
      return ListView(
        children: [
          EmptyState(
            SplyzoLanguageScope.of(context).chooseDeliveryAddress,
            SplyzoLanguageScope.of(context).weShowNearbySuppliersAfterChecking,
            icon: Icons.location_on_outlined,
            action: ActionButton(
              SplyzoLanguageScope.of(context).chooseAddress,
              () async => push(context, const AddressesPage()),
            ),
          ),
        ],
      );
    }
    final api = scope.api;
    return RemotePage<List<Data>>(
      key: ValueKey(locationKey),
      load: api.categories,
      builder: (categories, reload) {
        final active =
            categories.any((c) => c['id'] == category) ? category : null;
        return Column(
          children: [
            Padding(
              padding: const EdgeInsets.all(12),
              child: Column(
                children: [
                  TextField(
                    controller: query,
                    textInputAction: TextInputAction.search,
                    onSubmitted: (value) => setState(() {
                      search = value.trim();
                      cursor = null;
                      previous.clear();
                    }),
                    decoration: InputDecoration(
                      hintText: SplyzoLanguageScope.of(
                        context,
                      ).searchSupplierName,
                      prefixIcon: const Icon(Icons.search),
                      suffixIcon: IconButton(
                        tooltip: SplyzoLanguageScope.of(
                          context,
                        ).clearSupplierSearch,
                        onPressed: () => setState(() {
                          query.clear();
                          search = '';
                          cursor = null;
                          previous.clear();
                        }),
                        icon: const Icon(Icons.close),
                      ),
                    ),
                  ),
                  const SizedBox(height: 8),
                  DropdownButton<String>(
                    isExpanded: true,
                    value: active ?? '',
                    items: [
                      DropdownMenuItem(
                        value: '',
                        child: Text(SplyzoLanguageScope.of(context).materials2),
                      ),
                      for (final c in categories)
                        DropdownMenuItem(
                          value: field(c, 'id'),
                          child: Text(
                            field(c, 'name'),
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                    ],
                    onChanged: (value) => setState(() {
                      category = value == '' ? null : value;
                      cursor = null;
                      previous.clear();
                    }),
                  ),
                  Text(
                    SplyzoLanguageScope.of(context).deliveringLine(
                      field(
                        scope.address!,
                        'locality',
                        SplyzoLanguageScope.of(context).yourSite,
                      ),
                    ),
                    style: const TextStyle(color: muted),
                  ),
                  TextButton(
                    onPressed: () => push(context, const AddressesPage()),
                    child: Text(
                      SplyzoLanguageScope.of(context).changeAddress,
                    ),
                  ),
                ],
              ),
            ),
            Expanded(
              child: RemotePage<CustomerPage>(
                key: ValueKey('$locationKey|$active|$search|$cursor'),
                beforeRefresh: () {
                  cursor = null;
                  previous.clear();
                },
                load: () => api.nearbySuppliers(
                  addressId,
                  category: active,
                  search: search,
                  cursor: cursor,
                ),
                builder: (page, refresh) {
                  final suppliers = page.items;
                  final repeatedCursor = page.nextCursor != null &&
                      (page.nextCursor == cursor ||
                          previous.contains(page.nextCursor));
                  final capped = page.capped || repeatedCursor;
                  return ListView(
                    padding: const EdgeInsets.all(12),
                    physics: const AlwaysScrollableScrollPhysics(),
                    children: [
                      if (suppliers.isEmpty && !capped)
                        EmptyState(
                          SplyzoLanguageScope.of(context).matchingSuppliers,
                          SplyzoLanguageScope.of(context)
                              .tryAnotherMaterialSupplierNameDelivery,
                          icon: Icons.storefront_outlined,
                        ),
                      for (final supplier in suppliers)
                        NearbySupplierCard(supplier, category: active),
                      if (previous.isNotEmpty)
                        OutlinedButton(
                          onPressed: () => setState(() {
                            cursor = previous.removeLast();
                          }),
                          child: Text(
                            SplyzoLanguageScope.of(context).previousPage,
                          ),
                        ),
                      MoreItemsDisclosure(show: capped),
                      if (page.nextCursor != null && !repeatedCursor)
                        OutlinedButton(
                          onPressed: () => setState(() {
                            previous.add(cursor);
                            cursor = page.nextCursor;
                          }),
                          child: Text(
                            SplyzoLanguageScope.of(context).moreSuppliers2,
                          ),
                        ),
                    ],
                  );
                },
              ),
            ),
          ],
        );
      },
    );
  }
}

class CategoryGrid extends StatelessWidget {
  const CategoryGrid({
    super.key,
    required this.categories,
    required this.selected,
    required this.onChanged,
    this.horizontal = false,
  });

  final bool horizontal;
  final List<Data> categories;
  final String? selected;
  final ValueChanged<String?> onChanged;

  Future<void> select(BuildContext context, List<Data> options) async {
    if (options.length < 2) {
      onChanged(options.isEmpty ? null : field(options.single, 'id'));
      return;
    }
    final value = await showModalBottomSheet<String>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      builder: (sheet) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 0, 20, 12),
              child: Text(
                categoryDepartment(
                    SplyzoLanguageScope.of(sheet), options.first),
                style: Theme.of(sheet).textTheme.titleLarge,
              ),
            ),
            for (final option in options)
              ListTile(
                title: Text(field(option, 'name')),
                selected: selected == option['id'],
                trailing: const Icon(Icons.chevron_right_rounded),
                onTap: () => Navigator.pop(sheet, field(option, 'id')),
              ),
            const SizedBox(height: 8),
          ],
        ),
      ),
    );
    if (value != null && context.mounted) onChanged(value);
  }

  @override
  Widget build(BuildContext context) {
    final departments = <String, List<Data>>{
      SplyzoLanguageScope.of(context).allMaterialsDepartment: [],
    };
    for (final category in categories) {
      (departments[categoryDepartment(
        SplyzoLanguageScope.of(context),
        category,
      )] ??= [])
          .add(category);
    }
    Widget tile(MapEntry<String, List<Data>> entry, double width) {
      final active = entry.value.isEmpty
          ? selected == null
          : entry.value.any((category) => category['id'] == selected);
      final photo =
          entry.value.isEmpty ? const <String, dynamic>{} : entry.value.first;
      return SizedBox(
        width: width,
        child: Semantics(
          button: true,
          selected: active,
          child: Material(
            color: active ? SplyzoColors.mintSoft : Colors.white,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(16),
              side: BorderSide(color: active ? accent : line),
            ),
            clipBehavior: Clip.antiAlias,
            child: InkWell(
              onTap: () => select(context, entry.value),
              child: Padding(
                padding: const EdgeInsets.fromLTRB(8, 8, 8, 11),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    CategoryThumbnail(photo, size: horizontal ? 60 : 76),
                    const SizedBox(height: 7),
                    Text(
                      entry.key,
                      textAlign: TextAlign.center,
                      maxLines: horizontal ? 2 : null,
                      overflow: horizontal ? TextOverflow.ellipsis : null,
                      style: const TextStyle(
                        fontSize: 12,
                        height: 1.25,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      );
    }

    if (horizontal) {
      final scale = MediaQuery.textScalerOf(context).scale(12) / 12;
      return SizedBox(
        height: 90 + 34 * scale,
        child: ListView.separated(
          scrollDirection: Axis.horizontal,
          itemCount: departments.length,
          separatorBuilder: (_, __) => const SizedBox(width: 9),
          itemBuilder: (_, index) =>
              tile(departments.entries.elementAt(index), 90 + 15 * scale),
        ),
      );
    }
    return LayoutBuilder(
      builder: (context, constraints) {
        const gap = 10.0;
        final width = (constraints.maxWidth - gap) / 2;
        final entries = departments.entries.toList();
        return Column(
          children: [
            for (var i = 0; i < entries.length; i += 2)
              Padding(
                padding: EdgeInsets.only(top: i == 0 ? 0 : gap),
                child: IntrinsicHeight(
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      tile(entries[i], width),
                      if (i + 1 < entries.length) ...[
                        const SizedBox(width: gap),
                        tile(entries[i + 1], width),
                      ],
                    ],
                  ),
                ),
              ),
          ],
        );
      },
    );
  }
}

class ProductGrid extends StatelessWidget {
  const ProductGrid({
    super.key,
    required this.products,
    required this.empty,
    this.compact = false,
  });
  final List<Data> products;
  final String empty;
  final bool compact;
  @override
  Widget build(BuildContext context) {
    if (products.isEmpty) {
      return EmptyState(SplyzoLanguageScope.of(context).nothingHereYet, empty);
    }
    return LayoutBuilder(
      builder: (context, constraints) {
        final scale = MediaQuery.textScalerOf(context).scale(14) / 14;
        final columns = compact
            ? (constraints.maxWidth >= 200 && scale <= 1.6 ? 2 : 1)
            : (constraints.maxWidth / (142 * scale)).floor().clamp(1, 4);
        final gap = compact ? 8.0 : 12.0;
        final width = (constraints.maxWidth - (columns - 1) * gap) / columns;
        return Column(
          children: [
            for (var index = 0; index < products.length; index += columns)
              Padding(
                padding: EdgeInsets.only(top: index == 0 ? 0 : gap),
                child: IntrinsicHeight(
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      for (var column = 0;
                          column < columns && index + column < products.length;
                          column++) ...[
                        if (column > 0) SizedBox(width: gap),
                        SizedBox(
                          width: width,
                          child: ProductCard(
                            products[index + column],
                            compact: compact,
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
              ),
          ],
        );
      },
    );
  }
}

/// Batch 9 customer truth (B5): a master product is sellable only with an
/// approved gallery photo. Legacy approved listings on a no-photo product,
/// deactivated/archived offers and duplicate supplier listings must never
/// read as buyable, even if a stale/legacy payload still carries them.
/// Explicit backend flags win; absence of a flag is not invented either way
/// except for the photo, which the card/detail payload itself proves.
bool productHasApprovedPhoto(Data product) {
  if (product['hasApprovedPhoto'] == true) return true;
  if (product['hasApprovedPhoto'] == false) return false;
  // Gallery only: any-image is not proof. A legacy imageUrl (legacy
  // CATALOG_IMAGE media / old product.imageUrl) with an empty or
  // missing gallery must never make a product sellable.
  return rows(product['images']).any((image) => field(image, 'id').isNotEmpty);
}

/// Cover path from the approved gallery only. The flat imageUrl is
/// honoured only when the payload explicitly proves an approved
/// gallery photo (hasApprovedPhoto) and carries no gallery list to
/// contradict it; an empty images list always wins over imageUrl.
String? galleryCoverPath(Data product) {
  final images = rows(product['images'])
      .where((image) => field(image, 'id').isNotEmpty)
      .toList();
  if (images.isNotEmpty) {
    return '/api/v2/catalog/images/${images.first['id']}';
  }
  if (product.containsKey('images')) return null;
  if (product['hasApprovedPhoto'] != true) return null;
  final url = product['imageUrl']?.toString();
  return (url != null && url.startsWith('/api/v2/catalog/images/'))
      ? url
      : null;
}

bool productIsSellable(Data product) =>
    product['active'] != false &&
    product['archivedAt'] == null &&
    productHasApprovedPhoto(product);

bool offerIsSellable(Data offer, {Data? product}) {
  final status = field(offer, 'listingStatus', field(offer, 'status'));
  if (status.isNotEmpty && status != 'APPROVED') return false;
  if (offer['active'] == false ||
      offer['available'] == false ||
      offer['archivedAt'] != null ||
      offer['deletedAt'] != null ||
      offer['productActive'] == false ||
      offer['hasApprovedPhoto'] == false ||
      offer['supplierSuspended'] == true) {
    return false;
  }
  final approval = field(offer, 'supplierApproval');
  if (approval.isNotEmpty && approval != 'APPROVED') return false;
  // An explicitly out-of-stock offer must never read as ADD-able in the
  // sheet/detail; a missing stock field is not invented either way.
  if (field(offer, 'stockStatus').trim().toUpperCase() == 'OUT_OF_STOCK') {
    return false;
  }
  if (product != null && !productIsSellable(product)) return false;
  return true;
}

String _offerDuplicateKey(Data offer) {
  final supplierId = field(offer, 'supplierId');
  // Only a real supplier id identifies a supplier. Falling back to the
  // display name collapsed two different suppliers who share a name
  // (and every nameless offer) into one; without an id the offer's
  // own id is the key, so nothing is deduped on a guess.
  // Internal dedupe key only (never shown): a supplier id keys by
  // supplier, a missing id keys by the offer's own id with a '#'
  // marker no UUID can start with.
  final supplierKey = supplierId.isNotEmpty
      ? supplierId
      : '#${field(offer, 'id', field(offer, 'listingId'))}';
  return [field(offer, 'productId'), supplierKey].join('|');
}

/// Is the card price a starting ("from") price? True when the backend
/// counts more than one option/offer, or when the eligible offers on
/// the card still dedupe to more than one supplier offer. The deduped
/// count can only raise the claim, never lower it: eligibleOffers may
/// be a truncated subset, so one shown offer does not prove the
/// backend offerCount wrong.
bool priceIsFrom(Data product) {
  bool many(Object? value) => value is int && value > 1;
  if (many(product['optionCount']) || many(product['offerCount'])) {
    return true;
  }
  final eligible =
      rows(product['eligibleOffers']).where((o) => offerIsSellable(o)).toList();
  return dedupeOffers(eligible).length > 1;
}

/// One visible offer per supplier+product across ALL units (Batch 9):
/// collapse legacy duplicate unit rows from the same supplier to the
/// first (backend-canonical) one. Prices across units are not
/// comparable, so never keep the numerically cheapest unit row.
List<Data> dedupeOffers(List<Data> offers) {
  final seen = <String>{};
  return [
    for (final offer in offers)
      if (seen.add(_offerDuplicateKey(offer))) offer,
  ];
}

List<Data> sellableOffers(List<Data> offers, {Data? product}) => dedupeOffers(
      offers.where((o) => offerIsSellable(o, product: product)).toList(),
    );

/// True only when the payload itself proves there is no nearby offer for
/// the chosen address: an explicit eligibleOffers list that filters to
/// nothing (and is not truncated). A missing list proves nothing.
bool productKnownNoNearby(Data product, {required bool hasAddress}) =>
    hasAddress &&
    product.containsKey('eligibleOffers') &&
    product['offersTruncated'] != true &&
    sellableOffers(rows(product['eligibleOffers']), product: product).isEmpty;

class ProductPhoto extends StatelessWidget {
  const ProductPhoto(this.product, {super.key, this.height = 120});
  final Data product;
  final double height;
  @override
  Widget build(BuildContext context) {
    final api = CustomerScope.of(context).api;
    final uri = api.imageUri(galleryCoverPath(product));
    final fallback = Center(
      child: Icon(
        materialIcon(field(product, 'name')),
        size: 44,
        color: ink.withValues(alpha: .35),
      ),
    );
    return Container(
      height: height,
      width: double.infinity,
      decoration: BoxDecoration(
        color: SplyzoColors.mintSoft,
        borderRadius: BorderRadius.circular(16),
      ),
      child: uri == null
          ? fallback
          : ClipRRect(
              borderRadius: BorderRadius.circular(16),
              child: Image.network(
                uri.toString(),
                fit: BoxFit.contain,
                errorBuilder: (_, e, st) => fallback,
              ),
            ),
    );
  }
}

class ProductCard extends StatelessWidget {
  const ProductCard(this.product, {super.key, this.compact = false});
  final Data product;
  final bool compact;
  @override
  Widget build(BuildContext context) {
    final sellable = productIsSellable(product);
    return Material(
      color: Colors.white,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(20),
        side: const BorderSide(color: line),
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: () => push(context, ProductPage(product)),
        child: Padding(
          padding: EdgeInsets.all(compact ? 7 : 12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              AspectRatio(
                aspectRatio: 1.28,
                child: ProductPhoto(product),
              ),
              SizedBox(height: compact ? 7 : 12),
              Text(
                field(
                  object(product['category']),
                  'name',
                  SplyzoLanguageScope.of(context).buildingMATERIAL,
                ),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  color: muted,
                  fontSize: 9,
                  fontWeight: FontWeight.w700,
                  letterSpacing: .4,
                ),
              ),
              const SizedBox(height: 5),
              Text(
                field(product, 'name'),
                maxLines: compact ? 3 : 2,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontWeight: FontWeight.w700,
                  fontSize: compact ? 12 : 13,
                  height: 1.35,
                ),
              ),
              const Spacer(),
              const SizedBox(height: 10),
              if (!sellable)
                Text(
                  productHasApprovedPhoto(product)
                      ? SplyzoLanguageScope.of(context).currentlyUnavailable
                      : SplyzoLanguageScope.of(context).photoPending,
                  style: const TextStyle(
                      color: muted, fontSize: 11, fontWeight: FontWeight.w700),
                )
              else if (productKnownNoNearby(
                product,
                hasAddress: CustomerScope.of(context).address != null,
              ))
                Text(
                  SplyzoLanguageScope.of(context).noNearbySupplier,
                  style: const TextStyle(
                      color: muted, fontSize: 11, fontWeight: FontWeight.w700),
                )
              else if (hasUsablePrice(product['fromPrice']))
                Text.rich(
                  TextSpan(
                    // A fromPrice spanning several sizes or supplier
                    // offers is a starting price, never the exact price.
                    text:
                        '${priceIsFrom(product) ? SplyzoLanguageScope.of(context).from : ''}${price(product['fromPrice'], SplyzoLanguageScope.of(context))}',
                    style: const TextStyle(
                      fontWeight: FontWeight.w800,
                      fontSize: 16,
                    ),
                    children: [
                      TextSpan(
                        text: ' / ${field(product, 'fromUnit').toLowerCase()}',
                        style: const TextStyle(
                          color: muted,
                          fontSize: 11,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ],
                  ),
                )
              else
                Text(
                  SplyzoLanguageScope.of(context).priceAfterAddress,
                  style: const TextStyle(color: muted, fontSize: 11),
                ),
              const SizedBox(height: 8),
              // Unavailable is said once above; no second grey ADD row.
              if (sellable)
                Semantics(
                  button: true,
                  label:
                      '${SplyzoLanguageScope.of(context).add} ${field(product, 'name')}',
                  child: InkWell(
                    key: ValueKey('add-${product['id']}'),
                    borderRadius: BorderRadius.circular(12),
                    onTap: sellable
                        ? () => showAddSupplierSheet(context, product)
                        : null,
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(minHeight: 48),
                      child: Row(
                        children: [
                          Expanded(
                            child: Text(
                              sellable
                                  ? SplyzoLanguageScope.of(context).add
                                  : SplyzoLanguageScope.of(context)
                                      .currentlyUnavailable,
                              style: TextStyle(
                                fontSize: 13,
                                color: sellable ? green : muted,
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                          ),
                          Icon(
                            sellable
                                ? Icons.add_circle_rounded
                                : Icons.block_rounded,
                            size: 22,
                            color: sellable ? green : muted,
                          ),
                        ],
                      ),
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

/// Truthful supplier terms for one backend offer: price, pack, delivery
/// charge, minimum order amount/quantity and stock — each line only when
/// the backend sent that field, so nothing is invented or leaked from
/// another supplier or area.
String offerTermsText(BuildContext context, Data offer) {
  final strings = SplyzoLanguageScope.of(context);
  final pack = field(offer, 'packSize', '1');
  final minimumPaise = offer['minimumPaise']?.toString();
  final stock = field(offer, 'stockStatus');
  return [
    if (hasUsablePrice(offer['unitPrice']))
      pack == '1' || pack == '1.000'
          ? '${price(offer['unitPrice'], strings)} / ${field(offer, 'unitCode').toLowerCase()}'
          : strings.packLine(price(offer['unitPrice'], strings),
              field(offer, 'unitCode'), pack),
    if (offer['deliveryFeePaise'] != null)
      '${strings.deliveryFee}: ${money(offer['deliveryFeePaise'])}',
    if (minimumPaise != null && minimumPaise != '0')
      '${strings.minimumOrder}: ${money(offer['minimumPaise'])}',
    if (field(offer, 'minOrderQty').isNotEmpty &&
        field(offer, 'minOrderQty') != '0')
      field(offer, 'stepQty').isNotEmpty && field(offer, 'stepQty') != '0'
          ? strings.minimumIncrementsLine(field(offer, 'minOrderQty'),
              field(offer, 'unitCode'), field(offer, 'stepQty'))
          : '${strings.minimumQuantity}: ${field(offer, 'minOrderQty')} ${field(offer, 'unitCode')}',
    if (offer['taxInclusive'] is bool)
      offer['taxInclusive'] == true
          ? strings.taxIncluded
          : strings.taxCalculatedCheckout,
    if (stock.isNotEmpty) strings.supplierStockStatusLabel(stock),
  ].join('\n');
}

/// ADD = choose a nearby eligible supplier (Kabir decision). Only offers the
/// backend marked eligible for the current address are shown, with price,
/// delivery charge and minimum. If the address/account changes while the
/// sheet is open, the choice is refused instead of adding a stale offer.
Future<void> showAddSupplierSheet(BuildContext context, Data product) async {
  final scope = CustomerScope.of(context);
  final strings = SplyzoLanguageScope.of(context);
  final offers = sellableOffers(
    rows(product['eligibleOffers'])
        .where((o) => field(o, 'listingId').isNotEmpty)
        .toList(),
    product: product,
  );
  if (offers.isEmpty) {
    final noAddress = scope.address == null;
    await showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      builder: (sheet) => SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
          child: Column(
            key: const Key('no-nearby-supplier-sheet'),
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                  !productHasApprovedPhoto(product)
                      ? strings.photoPending
                      : noAddress
                          ? strings.chooseDeliveryAddressFirst
                          : strings.noNearbySupplier,
                  style: Theme.of(sheet).textTheme.titleLarge),
              if (!productHasApprovedPhoto(product)) ...[
                const SizedBox(height: 4),
                Text(strings.currentlyUnavailable,
                    style: const TextStyle(color: muted)),
              ],
              const SizedBox(height: 4),
              Text(field(product, 'name'),
                  style: const TextStyle(color: muted)),
              const SizedBox(height: 16),
              ActionButton(
                  noAddress ? strings.chooseAddress : strings.changeAddress,
                  () async {
                Navigator.pop(sheet);
                push(context, const AddressesPage());
              }),
              const SizedBox(height: 8),
              ActionButton(
                strings.suggestProduct,
                () async {
                  Navigator.pop(sheet);
                  push(context,
                      SuggestProductPage(search: field(product, 'name')));
                },
                tonal: true,
              ),
            ],
          ),
        ),
      ),
    );
    return;
  }
  final epoch = scope.epoch;
  final addressId = field(scope.address ?? {}, 'id');
  final chosen = await showModalBottomSheet<Data>(
    context: context,
    showDragHandle: true,
    isScrollControlled: true,
    builder: (sheet) => SafeArea(
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxHeight: MediaQuery.sizeOf(sheet).height * .75,
        ),
        child: ListView(
          key: const Key('add-supplier-sheet'),
          shrinkWrap: true,
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
          children: [
            Text(
              strings.chooseSupplier,
              style: Theme.of(sheet).textTheme.titleLarge,
            ),
            const SizedBox(height: 4),
            Text(field(product, 'name'), style: const TextStyle(color: muted)),
            const SizedBox(height: 12),
            for (final offer in offers)
              Card(
                child: Builder(builder: (context) {
                  final terms = offerTermsText(context, offer);
                  final lines = terms.split('\n');
                  final hasPrice = hasUsablePrice(offer['unitPrice']);
                  final minimum = field(offer, 'minOrderQty', '1');
                  final minimumValue = double.tryParse(minimum) ?? 1;
                  return ListTile(
                    key: ValueKey('add-offer-${offer['listingId']}'),
                    minTileHeight: 56,
                    leading: const Icon(Icons.storefront_rounded, color: green),
                    title: Text(
                      field(offer, 'supplierName', strings.chooseSupplier),
                      style: const TextStyle(fontWeight: FontWeight.w800),
                    ),
                    subtitle: Text.rich(
                      TextSpan(children: [
                        // Price first and bold; delivery/minimum/stock
                        // stay as plain supporting lines below it. With
                        // no usable price nothing is dressed up as one.
                        TextSpan(
                          text: lines.first,
                          style: hasPrice
                              ? const TextStyle(
                                  fontWeight: FontWeight.w800,
                                  color: green,
                                )
                              : null,
                        ),
                        if (lines.length > 1)
                          TextSpan(text: '\n${lines.skip(1).join('\n')}'),
                      ]),
                    ),
                    trailing: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 14,
                        vertical: 8,
                      ),
                      decoration: BoxDecoration(
                        color: green,
                        borderRadius: BorderRadius.circular(10),
                      ),
                      // Tapping adds the supplier minimum, so the button
                      // says that quantity up front: no min-qty surprise.
                      child: Text(
                        minimumValue > 1
                            ? '${strings.add} $minimum ${field(offer, 'unitCode')}'
                            : strings.add,
                        style: const TextStyle(
                          color: Colors.white,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                    ),
                    onTap: () => Navigator.pop(sheet, offer),
                  );
                }),
              ),
            if (product['offersTruncated'] == true)
              TextButton(
                onPressed: () {
                  Navigator.pop(sheet);
                  push(context, ProductPage(product));
                },
                child: Text(strings.viewOffers),
              ),
          ],
        ),
      ),
    ),
  );
  if (chosen == null || !context.mounted) return;
  if (scope.epoch != epoch || field(scope.address ?? {}, 'id') != addressId) {
    notice(context, strings.chooseAddressFirst);
    return;
  }
  try {
    await _addOfferToCart(
      context,
      {
        ...chosen,
        'id': field(chosen, 'listingId'),
        'productId': field(product, 'id'),
        'productName': field(product, 'name'),
      },
      product,
      field(chosen, 'minOrderQty', '1'),
    );
  } catch (error) {
    if (context.mounted) {
      notice(
        context,
        error is CustomerProblem
            ? error.localizedMessage(strings)
            : strings.couldNotOpen,
      );
    }
  }
}

class CatalogPage extends StatefulWidget {
  const CatalogPage({
    super.key,
    this.category,
    this.search,
    this.supplier,
    this.supplierName,
  });
  final String? category, search, supplier, supplierName;
  @override
  State<CatalogPage> createState() => _CatalogPageState();
}

class _CatalogPageState extends State<CatalogPage> {
  final List<Data> products = [];
  late final TextEditingController query = TextEditingController(
    text: widget.search ?? '',
  );
  String search = '';
  String? cursor;
  final _seenCursors = <String>{};
  bool capped = false;
  String? error;
  bool loading = false;
  bool started = false;
  int generation = 0;
  String? scopeKey;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final scope = CustomerScope.of(context);
    final key = scope.addressScope;
    if (!started) {
      started = true;
      scopeKey = key;
      search = query.text.trim();
      load();
    } else if (scopeKey != key) {
      // Address/account changed: old prices/offers are stale. Drop them
      // before reloading so nothing from the old address can be added.
      scopeKey = key;
      products.clear();
      cursor = null;
      _seenCursors.clear();
      capped = false;
      error = null;
      load();
    }
  }

  @override
  void dispose() {
    query.dispose();
    super.dispose();
  }

  Future<void> load({bool more = false}) async {
    final request = ++generation;
    final scope = CustomerScope.of(context);
    final epoch = scope.epoch;
    final addressEpoch = scope.addressEpoch;
    final requestedCursor = more ? cursor : null;
    if (search.length > 80) {
      setState(() {
        loading = false;
        error = context.splyzo.use80CharactersOrFewerToSearch;
        cursor = null;
      });
      return;
    }
    setState(() {
      loading = true;
      error = null;
    });
    try {
      final page = await scope.api.products(
        category: widget.category,
        supplier: widget.supplier,
        search: search,
        cursor: requestedCursor,
        addressId: scope.address?['id']?.toString(),
      );
      if (!mounted ||
          request != generation ||
          scope.epoch != epoch ||
          scope.addressEpoch != addressEpoch) {
        return;
      }
      setState(() {
        if (!more) {
          products.clear();
          _seenCursors.clear();
        }
        for (final product in page.items) {
          if (!products.any((p) => p['id'] == product['id'])) {
            products.add(product);
          }
        }
        if (page.nextCursor != null &&
            (page.nextCursor == requestedCursor ||
                !_seenCursors.add(page.nextCursor!))) {
          cursor = null;
          capped = true;
        } else {
          cursor = page.nextCursor;
          capped = page.capped;
        }
        loading = false;
      });
    } catch (problem) {
      if (!mounted ||
          request != generation ||
          scope.epoch != epoch ||
          scope.addressEpoch != addressEpoch) {
        return;
      }
      setState(() {
        loading = false;
        error = problem is CustomerProblem
            ? problem.localizedMessage(context.splyzo)
            : context.splyzo.couldNotLoadMaterialsTryAgain;
        if (!more) cursor = null;
      });
    }
  }

  void submit(String value) {
    search = value.trim();
    load();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Text(
          widget.supplierName ?? SplyzoLanguageScope.of(context).materials,
        ),
        actions: [
          IconButton(
            tooltip: SplyzoLanguageScope.of(context).refresh,
            onPressed: () => load(),
            icon: const Icon(Icons.refresh),
          ),
        ],
      ),
      body: SafeArea(
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.all(16),
              child: TextField(
                controller: query,
                textInputAction: TextInputAction.search,
                onSubmitted: submit,
                decoration: InputDecoration(
                  hintText: SplyzoLanguageScope.of(context).searchMaterials,
                  prefixIcon: const Icon(Icons.search),
                  suffixIcon: IconButton(
                    tooltip: SplyzoLanguageScope.of(context).clearSearch,
                    onPressed: () {
                      query.clear();
                      submit('');
                    },
                    icon: const Icon(Icons.close),
                  ),
                ),
              ),
            ),
            if (loading) const LinearProgressIndicator(),
            Expanded(
              child: RefreshIndicator(
                onRefresh: () => load(),
                child: ListView(
                  padding: const EdgeInsets.all(22),
                  physics: const AlwaysScrollableScrollPhysics(),
                  children: [
                    if (error != null) ...[
                      Text(error!),
                      if (products.isNotEmpty)
                        Text(
                          SplyzoLanguageScope.of(
                            context,
                          ).showingPreviouslyLoadedResults,
                        ),
                      TextButton(
                        onPressed: () => load(),
                        child: Text(
                          SplyzoLanguageScope.of(context).retry,
                        ),
                      ),
                    ],
                    if (products.isNotEmpty || (!loading && error == null))
                      ProductGrid(
                        products: products,
                        empty: capped
                            ? SplyzoLanguageScope.of(context)
                                .moreMaterialsExistBeyondList
                            : SplyzoLanguageScope.of(context)
                                .noMaterialsMatchSearch,
                      ),
                    MoreItemsDisclosure(show: capped && !loading),
                    if (!loading &&
                        error == null &&
                        products.isEmpty &&
                        !capped)
                      ActionButton(
                        SplyzoLanguageScope.of(context).suggestProduct,
                        () async => push(
                          context,
                          SuggestProductPage(
                            search: search,
                            categoryId: widget.category,
                          ),
                        ),
                      ),
                    if (cursor != null && !loading && error == null)
                      Padding(
                        padding: const EdgeInsets.only(top: 20),
                        child: OutlinedButton(
                          onPressed: () => load(more: true),
                          child: Text(
                            SplyzoLanguageScope.of(context).loadMore,
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class ProductPage extends StatefulWidget {
  const ProductPage(
    this.product, {
    super.key,
    this.initialOfferId,
    this.initialQuantity,
  });
  final Data product;
  final String? initialOfferId, initialQuantity;

  @override
  State<ProductPage> createState() => _ProductPageState();
}

class _ProductPageState extends State<ProductPage> {
  late Data selected = widget.product;

  @override
  Widget build(BuildContext context) {
    final scope = CustomerScope.of(context);
    final api = scope.api;
    final requestedProduct = selected;
    final productId = field(requestedProduct, 'id');
    return Scaffold(
      appBar: AppBar(
        title: Text(SplyzoLanguageScope.of(context).materialDetails),
        actions: [
          IconButton(
            tooltip: SplyzoLanguageScope.of(context).viewCart,
            onPressed: () => push(context, const CartPage()),
            icon: const Icon(Icons.shopping_cart_outlined),
          ),
        ],
      ),
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 760),
            child: RemotePage<Data>(
              key: ValueKey('${scope.addressScope}|$productId'),
              load: () async {
                final legacy = !await api.supports(
                  'catalog.exact-product-detail',
                );
                return {
                  'product': legacy
                      ? requestedProduct
                      : await api.productDetail(productId),
                  'options': {'items': <Data>[]},
                  'offers': {'items': <Data>[]},
                  'legacy': legacy,
                };
              },
              builder: (data, reload) => _ProductDetailBody(
                key: ValueKey('${scope.addressScope}|$productId'),
                product: object(data['product']),
                optionsPage: object(data['options']),
                offersPage: object(data['offers']),
                legacy: data['legacy'] == true,
                initialOfferId: productId == widget.product['id']
                    ? widget.initialOfferId
                    : null,
                initialQuantity: productId == widget.product['id']
                    ? widget.initialQuantity
                    : null,
                onSelect: (value) => setState(() => selected = value),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class ProductGallery extends StatefulWidget {
  const ProductGallery(this.product, {super.key});
  final Data product;

  @override
  State<ProductGallery> createState() => _ProductGalleryState();
}

class _ProductGalleryState extends State<ProductGallery> {
  final controller = PageController();
  int index = 0;
  Timer? rotation;

  @override
  void initState() {
    super.initState();
    rotation = Timer.periodic(const Duration(seconds: 4), (_) {
      if (!mounted || !controller.hasClients) return;
      if (ModalRoute.of(context)?.isCurrent == false ||
          !TickerMode.valuesOf(context).enabled ||
          MediaQuery.disableAnimationsOf(context) ||
          (WidgetsBinding.instance.lifecycleState != null &&
              WidgetsBinding.instance.lifecycleState !=
                  AppLifecycleState.resumed)) {
        return;
      }
      final count = rows(
        widget.product['images'],
      ).where((image) => field(image, 'id').isNotEmpty).length;
      if (count < 2 || controller.position.isScrollingNotifier.value) return;
      controller.animateToPage(
        (index + 1) % count,
        duration: const Duration(milliseconds: 300),
        curve: Curves.easeInOut,
      );
    });
  }

  void pauseRotation() {
    rotation?.cancel();
    rotation = null;
  }

  @override
  void dispose() {
    pauseRotation();
    controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final images = rows(
      widget.product['images'],
    ).where((image) => field(image, 'id').isNotEmpty).toList();
    // Backend cap disclosed, never presented as the whole gallery.
    final imagesTruncated = widget.product['imagesTruncated'] == true;
    final height = (MediaQuery.sizeOf(context).width * .74).clamp(220.0, 320.0);
    if (images.isEmpty) return ProductPhoto(widget.product, height: height);
    return Column(
      children: [
        Listener(
          onPointerDown: (_) => pauseRotation(),
          child: SizedBox(
            height: height,
            child: PageView.builder(
              key: const Key('approved-product-gallery'),
              controller: controller,
              itemCount: images.length,
              onPageChanged: (value) => setState(() => index = value),
              itemBuilder: (_, i) => ProductPhoto({
                ...widget.product,
                'imageUrl': '/api/v2/catalog/images/${images[i]['id']}',
              }, height: height),
            ),
          ),
        ),
        if (imagesTruncated)
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: Text(
              SplyzoLanguageScope.of(context).productPhotosTruncated,
              key: const Key('product-photos-truncated'),
              textAlign: TextAlign.center,
              style: const TextStyle(color: muted, fontSize: 12),
            ),
          ),
        if (images.length > 1)
          Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              IconButton(
                tooltip: SplyzoLanguageScope.of(context).previousPhoto,
                onPressed: index == 0
                    ? null
                    : () {
                        pauseRotation();
                        controller.previousPage(
                          duration: const Duration(milliseconds: 200),
                          curve: Curves.easeOut,
                        );
                      },
                icon: const Icon(Icons.chevron_left_rounded),
              ),
              Flexible(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Wrap(
                      alignment: WrapAlignment.center,
                      spacing: 6,
                      runSpacing: 4,
                      children: [
                        for (var i = 0; i < images.length; i++)
                          AnimatedContainer(
                            duration: MediaQuery.disableAnimationsOf(context)
                                ? Duration.zero
                                : const Duration(milliseconds: 180),
                            width: i == index ? 18 : 7,
                            height: 7,
                            decoration: BoxDecoration(
                              color: i == index ? ink : line,
                              borderRadius: BorderRadius.circular(8),
                            ),
                          ),
                      ],
                    ),
                    const SizedBox(height: 4),
                    Text(
                      SplyzoLanguageScope.of(
                        context,
                      ).photoLine(index + 1, images.length),
                      textAlign: TextAlign.center,
                      style: const TextStyle(color: muted, fontSize: 12),
                    ),
                  ],
                ),
              ),
              IconButton(
                tooltip: SplyzoLanguageScope.of(context).nextPhoto,
                onPressed: index + 1 == images.length
                    ? null
                    : () {
                        pauseRotation();
                        controller.nextPage(
                          duration: const Duration(milliseconds: 200),
                          curve: Curves.easeOut,
                        );
                      },
                icon: const Icon(Icons.chevron_right_rounded),
              ),
            ],
          ),
      ],
    );
  }
}

class _ProductDetailBody extends StatefulWidget {
  const _ProductDetailBody({
    super.key,
    required this.product,
    required this.optionsPage,
    required this.offersPage,
    required this.legacy,
    required this.onSelect,
    this.initialOfferId,
    this.initialQuantity,
  });
  final Data product, optionsPage, offersPage;
  final bool legacy;
  final String? initialOfferId, initialQuantity;
  final ValueChanged<Data> onSelect;

  @override
  State<_ProductDetailBody> createState() => _ProductDetailBodyState();
}

class _ProductDetailBodyState extends State<_ProductDetailBody> {
  late List<Data> options = [widget.product];
  final List<Data> offers = [];
  bool optionsFailed = false, offersFailed = false;
  bool optionsLoading = false, offersLoading = false, started = false;

  /// True when the shown offers may not be the complete list: a capped
  /// page (truncated, no cursor), the deep-link search page cap, or a
  /// repeated cursor. While true, never auto-select the single shown
  /// offer and never claim a saved offer is unavailable.
  bool offersIncomplete = false;
  bool optionsIncomplete = false;
  final _offerCursorsSeen = <String>{};
  final _optionCursorsSeen = <String>{};
  String? optionCursor, offerCursor, selectedOffer;
  int informationTab = 0;
  bool fullDescription = false;
  final _quantities = <String, String>{};
  String? _cartError;
  String? _scopeKey;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final scope = CustomerScope.of(context);
    final key = scope.addressScope;
    if (started && _scopeKey != key) {
      // Address changed: previous supplier offers/prices are stale.
      _scopeKey = key;
      offers.clear();
      selectedOffer = null;
      offerCursor = null;
      offersIncomplete = false;
      _offerCursorsSeen.clear();
      _quantities.clear();
      _cartError = null;
      // Options are address-scoped too: drop the old page/cursor.
      options = [widget.product];
      optionCursor = null;
      optionsFailed = false;
      optionsIncomplete = false;
      _optionCursorsSeen.clear();
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        if (!widget.legacy) moreOptions();
        moreOffers();
      });
      return;
    }
    if (started) return;
    started = true;
    _scopeKey = key;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      if (!widget.legacy) moreOptions();
      moreOffers();
    });
  }

  Future<void> moreOptions() async {
    if (optionsLoading || widget.legacy) return;
    final scope = CustomerScope.of(context);
    final epoch = scope.epoch;
    setState(() {
      optionsLoading = true;
      optionsFailed = false;
    });
    try {
      final requested = optionCursor;
      final page = await scope.api.productOptions(
        field(widget.product, 'id'),
        cursor: requested,
      );
      if (!mounted || scope.epoch != epoch) return;
      setState(() {
        for (final option in page.items) {
          if (!options.any((p) => p['id'] == option['id'])) {
            options.add(option);
          }
        }
        if (page.nextCursor != null &&
            (page.nextCursor == requested ||
                !_optionCursorsSeen.add(page.nextCursor!))) {
          optionCursor = null;
          optionsIncomplete = true;
        } else {
          optionCursor = page.nextCursor;
          optionsIncomplete = page.capped;
        }
      });
    } catch (_) {
      if (mounted && scope.epoch == epoch) {
        setState(() => optionsFailed = true);
      }
    } finally {
      if (mounted && scope.epoch == epoch) {
        setState(() => optionsLoading = false);
      }
    }
  }

  Future<void> moreOffers() async {
    if (offersLoading) return;
    final scope = CustomerScope.of(context);
    final addressId = scope.address == null ? '' : field(scope.address!, 'id');
    // With a delivery address, always fetch fresh address-scoped offers:
    // eligibleOffers copied onto the catalog card can be stale (stock,
    // hours, rate or address may have changed since the card loaded).
    // Guests (no address) keep the previous behaviour; public offers hide
    // price/ADD by design. A legacy backend has no address offers endpoint,
    // so it also keeps the previous card/legacy path.
    final addressScoped = addressId.isNotEmpty && !widget.legacy;
    if (!addressScoped) {
      final eligible = sellableOffers(
        rows(widget.product['eligibleOffers'])
            .where((o) => field(o, 'listingId').isNotEmpty)
            .toList(),
        product: widget.product,
      );
      if (eligible.isNotEmpty && offers.isEmpty) {
        setState(() {
          for (final offer in eligible) {
            offers.add({
              ...offer,
              'id': field(offer, 'listingId'),
              'productId': field(widget.product, 'id'),
            });
          }
          offersIncomplete = widget.product['offersTruncated'] == true;
          // Auto-select only a provably complete single offer.
          if (selectedOffer == null &&
              offers.length == 1 &&
              !offersIncomplete) {
            selectedOffer = field(offers.single, 'id');
          }
        });
        return;
      }
    }
    final epoch = scope.epoch;
    final productId = field(widget.product, 'id');
    final wanted = widget.initialOfferId;
    // The page is only valid for the account+address it was fetched under.
    bool stillCurrent() {
      if (!mounted) return false;
      final current = CustomerScope.of(context);
      final currentAddress =
          current.address == null ? '' : field(current.address!, 'id');
      return current.epoch == epoch && currentAddress == addressId;
    }

    Future<CustomerPage> fetchPage(String? cursor) async {
      if (addressScoped) {
        return scope.api.addressProductOfferPage(
          productId,
          addressId,
          cursor: cursor,
        );
      }
      if (widget.legacy) {
        // allPages fails loudly on a capped list, so this is complete.
        return CustomerPage(await scope.api.offers(productId), null);
      }
      return scope.api.productOfferPage(productId, cursor: cursor);
    }

    setState(() {
      offersLoading = true;
      offersFailed = false;
    });
    try {
      final requested = offerCursor;
      final page = await fetchPage(requested);
      final items = [...page.items];
      var next = page.nextCursor;
      var incomplete = page.capped;
      var searched = 0;
      bool wantedFound() =>
          wanted != null &&
          (items.any((o) => o['id'] == wanted) ||
              offers.any((o) => o['id'] == wanted));
      // Deep-link search: follow cursors for the saved offer, capped at
      // 20 further pages. Hitting the cap, a capped page, or a repeated
      // cursor means the list is incomplete — not that the saved offer
      // is unavailable.
      while (wanted != null &&
          selectedOffer == null &&
          !wantedFound() &&
          next != null) {
        if (searched >= 20) {
          incomplete = true;
          break;
        }
        if (next == requested || !_offerCursorsSeen.add(next)) {
          incomplete = true;
          next = null;
          break;
        }
        searched++;
        final result = await fetchPage(next);
        items.addAll(result.items);
        if (result.capped) incomplete = true;
        next = result.nextCursor;
      }
      if (next != null &&
          wanted == null &&
          (next == requested || _offerCursorsSeen.contains(next))) {
        incomplete = true;
        next = null;
      } else if (next != null && wanted == null) {
        _offerCursorsSeen.add(next);
      }
      if (!stillCurrent()) return;
      setState(() {
        final before = [...offers];
        for (final offer in items) {
          if (offer['productId'] == widget.product['id'] &&
              offerIsSellable(offer, product: widget.product) &&
              !offers.any((o) => o['id'] == offer['id'])) {
            offers.add(offer);
          }
        }
        // Legacy duplicates collapse to the first same-supplier
        // listing; a selection pointing at a collapsed duplicate moves
        // to the kept sibling instead of vanishing or double-showing.
        final collapsed = dedupeOffers(offers);
        if (collapsed.length != offers.length) {
          final keptIds = collapsed.map((o) => o['id']).toSet();
          Data? remap(String? id) {
            if (id == null || keptIds.contains(id)) return null;
            Data? gone;
            for (final o in before.followedBy(items)) {
              if (o['id'] == id) {
                gone = o;
                break;
              }
            }
            if (gone == null) return null;
            for (final o in collapsed) {
              if (_offerDuplicateKey(o) == _offerDuplicateKey(gone)) return o;
            }
            return null;
          }

          final selectedSibling = remap(selectedOffer);
          if (selectedSibling != null) {
            selectedOffer = field(selectedSibling, 'id');
          }
          // A deep-linked offer that was a collapsed duplicate selects
          // the kept same-supplier sibling from the same supplier.
          if (selectedOffer == null) {
            final wantedSibling = remap(wanted);
            if (wantedSibling != null) {
              selectedOffer = field(wantedSibling, 'id');
            }
          }
          offers
            ..clear()
            ..addAll(collapsed);
        }
        offerCursor = next;
        offersIncomplete = incomplete;
        if (selectedOffer == null) {
          if (wanted != null && offers.any((o) => o['id'] == wanted)) {
            selectedOffer = wanted;
          } else if (wanted == null &&
              offers.length == 1 &&
              offerCursor == null &&
              !offersIncomplete) {
            // Auto-select only when the single shown offer is complete.
            selectedOffer = field(offers.single, 'id');
          }
        }
      });
    } catch (_) {
      if (stillCurrent()) {
        setState(() => offersFailed = true);
      }
    } finally {
      if (mounted) {
        final stale = !stillCurrent();
        setState(() => offersLoading = false);
        // Account/address changed mid-fetch: the queued reload was blocked
        // by offersLoading, so fetch again under the new scope.
        if (stale) {
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (mounted) moreOffers();
          });
        }
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final product = widget.product;
    final spec = object(product['specification']);
    final definitions = {
      for (final definition in rows(product['attributeDefinitions']))
        field(definition, 'key'): definition,
    };
    final chosen = offers.where((o) => o['id'] == selectedOffer).toList();
    final offer = chosen.isEmpty ? null : chosen.single;
    final offerId = offer == null ? '' : field(offer, 'id');
    final quantity = offer == null
        ? ''
        : _quantities[offerId] ??
            (offerId == widget.initialOfferId
                ? widget.initialQuantity
                : null) ??
            field(offer, 'minOrderQty', '1');
    return Column(
      children: [
        Expanded(
          child: ListView(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 24),
            physics: const AlwaysScrollableScrollPhysics(),
            children: [
              ProductGallery(product, key: ValueKey(field(product, 'id'))),
              const SizedBox(height: 16),
              if (field(object(product['category']), 'name').isNotEmpty)
                Text(
                  field(object(product['category']), 'name').toUpperCase(),
                  style: const TextStyle(
                    color: accent,
                    fontWeight: FontWeight.w700,
                    fontSize: 12,
                    letterSpacing: .6,
                  ),
                ),
              const SizedBox(height: 6),
              Text(
                field(product, 'name'),
                style: Theme.of(context).textTheme.headlineSmall?.copyWith(
                      fontWeight: FontWeight.w800,
                      color: ink,
                    ),
              ),
              const SizedBox(height: 10),
              if (chosen.isNotEmpty)
                Text(
                  '${price(chosen.single['unitPrice'], SplyzoLanguageScope.of(context))} / ${field(chosen.single, 'unitCode').toLowerCase()}',
                  style: const TextStyle(
                    fontSize: 26,
                    fontWeight: FontWeight.w800,
                    color: ink,
                  ),
                )
              else if (productIsSellable(product) &&
                  hasUsablePrice(product['fromPrice']) &&
                  !offersLoading &&
                  !(started &&
                      offers.isEmpty &&
                      !offersIncomplete &&
                      !offersFailed))
                Text(
                  SplyzoLanguageScope.of(context).fromLine2(
                    price(
                      product['fromPrice'],
                      SplyzoLanguageScope.of(context),
                    ),
                    field(product, 'fromUnit').toLowerCase(),
                  ),
                  style: const TextStyle(
                    fontSize: 24,
                    fontWeight: FontWeight.w800,
                    color: ink,
                  ),
                ),
              if (product['netWeightKg'] != null)
                Text(
                  SplyzoLanguageScope.of(
                    context,
                  ).weightKgLine(product['netWeightKg']),
                ),
              if (optionsLoading) const LinearProgressIndicator(),
              if (optionsFailed)
                ActionButton(
                  SplyzoLanguageScope.of(context).couldLoadSizesTryAgain,
                  moreOptions,
                  tonal: true,
                ),
              if (options.length > 1 ||
                  optionCursor != null ||
                  optionsIncomplete) ...[
                Section(SplyzoLanguageScope.of(context).chooseSizeType),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    for (final option in options)
                      ChoiceChip(
                        key: ValueKey('physical-option-${option['id']}'),
                        label: Text(
                          field(option, 'optionLabel', field(option, 'name')),
                        ),
                        selected: option['id'] == product['id'],
                        onSelected: (_) {
                          if (option['id'] != product['id']) {
                            widget.onSelect(option);
                          }
                        },
                      ),
                  ],
                ),
                if (optionCursor != null)
                  ActionButton(
                    SplyzoLanguageScope.of(context).moreSizesTypes,
                    moreOptions,
                    tonal: true,
                  ),
                MoreItemsDisclosure(show: optionsIncomplete),
              ],
              Section(SplyzoLanguageScope.of(context).chooseSupplierOffer),
              if (offersLoading) const LinearProgressIndicator(),
              if (offersFailed)
                ActionButton(
                  SplyzoLanguageScope.of(context).couldLoadOffersTryAgain,
                  moreOffers,
                  tonal: true,
                ),
              Text(
                SplyzoLanguageScope.of(context).supplierOwnPricePackSizeOrder,
                style: const TextStyle(color: muted, fontSize: 12),
              ),
              const SizedBox(height: 12),
              if (offersIncomplete && !offersLoading)
                Padding(
                  padding: const EdgeInsets.only(bottom: 12),
                  child: Text(
                    SplyzoLanguageScope.of(
                      context,
                    ).moreSupplierOffersExistButCould,
                    key: const Key('offers-incomplete'),
                    style: const TextStyle(color: muted, fontSize: 12),
                  ),
                ),
              if (widget.initialOfferId != null &&
                  !offersIncomplete &&
                  !offersFailed &&
                  !offersLoading &&
                  started &&
                  selectedOffer != widget.initialOfferId &&
                  !offers.any((o) => o['id'] == widget.initialOfferId) &&
                  !(selectedOffer != null &&
                      offers.any((o) => o['id'] == selectedOffer)))
                Text(
                  SplyzoLanguageScope.of(
                    context,
                  ).savedSupplierOfferUnavailableChooseAnother,
                ),
              if (offers.isEmpty &&
                  !offersIncomplete &&
                  !offersFailed &&
                  !offersLoading &&
                  started)
                EmptyState(
                  !productHasApprovedPhoto(product)
                      ? SplyzoLanguageScope.of(context).photoPending
                      : CustomerScope.of(context).address == null
                          ? SplyzoLanguageScope.of(context)
                              .chooseDeliveryAddressFirst
                          : SplyzoLanguageScope.of(context).noNearbySupplier,
                  !productHasApprovedPhoto(product)
                      ? SplyzoLanguageScope.of(context).currentlyUnavailable
                      : SplyzoLanguageScope.of(context)
                          .tryAnotherSizeRequestBulkQuotation,
                  key: const Key('no-nearby-offers'),
                  action: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      ActionButton(
                        CustomerScope.of(context).address == null
                            ? SplyzoLanguageScope.of(context).chooseAddress
                            : SplyzoLanguageScope.of(context).changeAddress,
                        () async => push(context, const AddressesPage()),
                      ),
                      const SizedBox(height: 8),
                      ActionButton(
                        SplyzoLanguageScope.of(context).suggestProduct,
                        () async => push(
                          context,
                          SuggestProductPage(search: field(product, 'name')),
                        ),
                        tonal: true,
                      ),
                    ],
                  ),
                ),
              if (offers.length > 1 ||
                  offerCursor != null ||
                  selectedOffer == null)
                for (final offer in offers)
                  Card(
                    child: ListTile(
                      key: ValueKey('select-offer-${offer['id']}'),
                      selected: offer['id'] == selectedOffer,
                      leading: Icon(
                        offer['id'] == selectedOffer
                            ? Icons.radio_button_checked
                            : Icons.radio_button_off,
                        color: accent,
                      ),
                      title: Text(
                        field(
                          offer,
                          'supplierName',
                          SplyzoLanguageScope.of(context).supplierLabel,
                        ),
                      ),
                      subtitle: Text(offerTermsText(context, offer)),
                      onTap: () => setState(() {
                        selectedOffer = field(offer, 'id');
                        _cartError = null;
                      }),
                    ),
                  ),
              if (offerCursor != null)
                ActionButton(
                  SplyzoLanguageScope.of(context).moreSuppliers,
                  moreOffers,
                  tonal: true,
                ),
              if (chosen.isNotEmpty) ...[
                const SizedBox(height: 12),
                OfferCard(
                  chosen.single,
                  key: ValueKey(selectedOffer),
                  product: product,
                  initialQuantity: quantity,
                  hideAddButton: true,
                  restoredQuantity: selectedOffer == widget.initialOfferId &&
                      widget.initialQuantity != null,
                  onQuantityChanged: (value) => setState(() {
                    _quantities[offerId] = value;
                    _cartError = null;
                  }),
                ),
              ],
              const SizedBox(height: 16),
              DefaultTabController(
                key: const Key('product-information-tabs'),
                length: 3,
                initialIndex: informationTab,
                child: TabBar(
                  isScrollable: true,
                  dividerColor: Colors.transparent,
                  indicatorSize: TabBarIndicatorSize.tab,
                  indicator: BoxDecoration(
                    borderRadius: BorderRadius.circular(12),
                    color: SplyzoColors.mintSoft,
                  ),
                  labelColor: ink,
                  unselectedLabelColor: muted,
                  labelStyle: const TextStyle(
                    fontWeight: FontWeight.w700,
                    fontSize: 13,
                  ),
                  tabAlignment: TabAlignment.start,
                  onTap: (value) => setState(() => informationTab = value),
                  tabs: [
                    Tab(text: SplyzoLanguageScope.of(context).description),
                    Tab(text: SplyzoLanguageScope.of(context).specifications),
                    Tab(
                      text: SplyzoLanguageScope.of(
                        context,
                      ).returnExchangePolicy,
                    ),
                  ],
                ),
              ),
              if (informationTab == 0) ...[
                Section(SplyzoLanguageScope.of(context).aboutProduct),
                Panel(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        field(
                          product,
                          'description',
                          SplyzoLanguageScope.of(
                            context,
                          ).descriptionBeenPublishedYet,
                        ),
                        maxLines: fullDescription ? null : 5,
                        overflow:
                            fullDescription ? null : TextOverflow.ellipsis,
                      ),
                      if (field(product, 'description').length > 180)
                        TextButton(
                          onPressed: () => setState(
                            () => fullDescription = !fullDescription,
                          ),
                          child: Text(
                            fullDescription
                                ? SplyzoLanguageScope.of(context).showLess
                                : SplyzoLanguageScope.of(context).readMore,
                          ),
                        ),
                    ],
                  ),
                ),
              ],
              if (informationTab == 1) ...[
                Section(SplyzoLanguageScope.of(context).specifications),
                if (spec.isEmpty)
                  Text(
                    SplyzoLanguageScope.of(
                      context,
                    ).specificationsBeenPublishedYet,
                  )
                else
                  Panel(
                    child: Column(
                      children: [
                        for (final entry in spec.entries) ...[
                          if (entry.key != spec.keys.first)
                            const Divider(height: 1),
                          Padding(
                            padding: const EdgeInsets.symmetric(vertical: 6),
                            child: Row(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Expanded(
                                  child: Text(
                                    field(
                                      definitions[entry.key] ?? {},
                                      'label',
                                      SplyzoLanguageScope.of(
                                        context,
                                      ).specKeyLabel(entry.key),
                                    ),
                                    style: const TextStyle(color: muted),
                                  ),
                                ),
                                Expanded(
                                  child: Text(
                                    entry.value is bool
                                        ? (entry.value == true
                                            ? SplyzoLanguageScope.of(
                                                context,
                                              ).yes
                                            : SplyzoLanguageScope.of(
                                                context,
                                              ).no)
                                        : '${entry.value} ${field(definitions[entry.key] ?? {}, 'unitLabel')}'
                                            .trim(),
                                    textAlign: TextAlign.right,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
              ],
              if (informationTab == 2) ...[
                Section(
                  SplyzoLanguageScope.of(context).returnExchangePolicy,
                ),
                Panel(
                  child: chosen.isEmpty
                      ? Text(
                          SplyzoLanguageScope.of(
                            context,
                          ).chooseSupplierOfferViewReturnTerms,
                        )
                      : OfferReturnTerms(
                          field(chosen.single, 'id'),
                          key: ValueKey(selectedOffer),
                        ),
                ),
              ],
              if (widget.legacy)
                Padding(
                  padding: const EdgeInsets.only(top: 12),
                  child: Text(
                    SplyzoLanguageScope.of(
                      context,
                    ).moreMaterialDetailsMayAvailableNext,
                    style: const TextStyle(color: muted, fontSize: 12),
                  ),
                ),
              const SizedBox(height: 12),
              ActionButton(
                SplyzoLanguageScope.of(context).requestBulkQuote,
                () async => push(context, NewRfqPage(product: product)),
                tonal: true,
              ),
              if (!widget.legacy)
                SimilarMaterials(
                  key: ValueKey(field(product, 'id')),
                  productId: field(product, 'id'),
                ),
            ],
          ),
        ),
        Material(
          key: const Key('sticky-product-actions'),
          color: Colors.white,
          elevation: 10,
          child: SafeArea(
            top: false,
            minimum: const EdgeInsets.fromLTRB(16, 10, 16, 10),
            child: LayoutBuilder(
              builder: (context, constraints) {
                final strings = SplyzoLanguageScope.of(context);
                final noAddress = CustomerScope.of(context).address == null;
                final knownNoOffers = started &&
                    !offersLoading &&
                    !offersFailed &&
                    !offersIncomplete &&
                    offers.isEmpty;
                final summary = Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      field(product, 'name'),
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontWeight: FontWeight.w600,
                        fontSize: 13,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      offer == null
                          ? (knownNoOffers
                              ? (!productHasApprovedPhoto(product)
                                  ? strings.photoPending
                                  : noAddress
                                      ? strings.chooseDeliveryAddressFirst
                                      : strings.noNearbySupplier)
                              : (!productIsSellable(product) ||
                                      !hasUsablePrice(product['fromPrice'])
                                  ? strings.priceUnavailable
                                  : strings.fromLine3(
                                      price(product['fromPrice'], strings),
                                    )))
                          : '${price(offer['unitPrice'], strings)} / ${field(offer, 'unitCode').toLowerCase()}',
                      style: const TextStyle(
                        fontWeight: FontWeight.w800,
                        fontSize: 16,
                      ),
                    ),
                    if (offer != null)
                      Text(
                        SplyzoLanguageScope.of(context).quantityLine(quantity),
                        style: const TextStyle(color: muted, fontSize: 11),
                      ),
                  ],
                );
                // Never a dead disabled button once loading is done:
                // failed -> retry, empty -> address/suggest next step,
                // offers present -> choose supplier, chosen -> add.
                final action = offer != null
                    ? ActionButton(
                        strings.addToCart,
                        () async {
                          setState(() => _cartError = null);
                          try {
                            await _addOfferToCart(
                                context, offer, product, quantity);
                          } catch (error) {
                            if (mounted) {
                              setState(
                                () => _cartError = error is CustomerProblem
                                    ? error.localizedMessage(context.splyzo)
                                    : context.splyzo
                                        .couldNotAddThisMaterialPleaseTry,
                              );
                            }
                          }
                        },
                        key: ValueKey('sticky-cart-$offerId'),
                        icon: Icons.shopping_bag_outlined,
                      )
                    : offersLoading
                        ? OutlinedButton(
                            onPressed: null,
                            child: Text(strings.loadingOffers),
                          )
                        : offersFailed
                            ? OutlinedButton(
                                key: const Key('sticky-retry-offers'),
                                onPressed: moreOffers,
                                child: Text(strings.tryAgain),
                              )
                            : offers.isEmpty
                                ? OutlinedButton(
                                    key: const Key('sticky-empty-action'),
                                    onPressed: () => push(
                                      context,
                                      !productHasApprovedPhoto(product)
                                          ? SuggestProductPage(
                                              search: field(product, 'name'))
                                          : const AddressesPage(),
                                    ),
                                    child: Text(
                                      !productHasApprovedPhoto(product)
                                          ? strings.suggestProduct
                                          : noAddress
                                              ? strings.chooseAddress
                                              : strings.changeAddress,
                                    ),
                                  )
                                : OutlinedButton(
                                    onPressed: () async {
                                      final id =
                                          await showModalBottomSheet<String>(
                                        context: context,
                                        showDragHandle: true,
                                        isScrollControlled: true,
                                        builder: (sheet) => SafeArea(
                                          child: ConstrainedBox(
                                            constraints: BoxConstraints(
                                              maxHeight:
                                                  MediaQuery.sizeOf(sheet)
                                                          .height *
                                                      .7,
                                            ),
                                            child: ListView(
                                              shrinkWrap: true,
                                              padding:
                                                  const EdgeInsets.fromLTRB(
                                                16,
                                                0,
                                                16,
                                                16,
                                              ),
                                              children: [
                                                Text(
                                                  SplyzoLanguageScope.of(
                                                    sheet,
                                                  ).chooseSupplierShort,
                                                  style: Theme.of(
                                                    sheet,
                                                  ).textTheme.titleLarge,
                                                ),
                                                const SizedBox(height: 12),
                                                for (final item in offers)
                                                  ListTile(
                                                    key: ValueKey(
                                                        'sticky-offer-${item['id']}'),
                                                    title: Text(
                                                      field(
                                                        item,
                                                        'supplierName',
                                                        SplyzoLanguageScope.of(
                                                          context,
                                                        ).supplierLabel,
                                                      ),
                                                    ),
                                                    subtitle: Text(
                                                      offerTermsText(
                                                          context, item),
                                                    ),
                                                    trailing: const Icon(
                                                      Icons.chevron_right,
                                                    ),
                                                    onTap: () => Navigator.pop(
                                                      sheet,
                                                      field(item, 'id'),
                                                    ),
                                                  ),
                                              ],
                                            ),
                                          ),
                                        ),
                                      );
                                      if (mounted &&
                                          id != null &&
                                          offers.any((o) => o['id'] == id)) {
                                        setState(() {
                                          selectedOffer = id;
                                          _cartError = null;
                                        });
                                      }
                                    },
                                    child: Text(strings.chooseSupplierShort),
                                  );
                final stacked = constraints.maxWidth < 310 ||
                    MediaQuery.textScalerOf(context).scale(14) > 20;
                final actions = stacked
                    ? Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        mainAxisSize: MainAxisSize.min,
                        children: [summary, const SizedBox(height: 8), action],
                      )
                    : Row(
                        children: [
                          Expanded(child: summary),
                          const SizedBox(width: 12),
                          Flexible(child: action),
                        ],
                      );
                return Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    if (_cartError != null)
                      Row(
                        key: const Key('sticky-cart-error'),
                        children: [
                          Expanded(
                            child: Text(
                              _cartError!,
                              style: TextStyle(
                                color: Theme.of(context).colorScheme.error,
                                fontSize: 12,
                              ),
                            ),
                          ),
                          IconButton(
                            tooltip: SplyzoLanguageScope.of(
                              context,
                            ).dismissCartMessage,
                            onPressed: () => setState(() => _cartError = null),
                            icon: const Icon(Icons.close, size: 18),
                          ),
                        ],
                      ),
                    actions,
                  ],
                );
              },
            ),
          ),
        ),
      ],
    );
  }
}

Future<void> _addOfferToCart(
  BuildContext context,
  Data o,
  Data? product,
  String quantity,
) async {
  final s = CustomerScope.of(context);
  if (!s.signedIn) {
    await s.signInForOffer(
      productId: field(o, 'productId', field(product ?? {}, 'id')),
      offerId: field(o, 'id'),
      quantity: quantity,
      name: field(
        product ?? {},
        'name',
        field(o, 'productName', SplyzoLanguageScope.of(context).material),
      ),
    );
    return;
  }
  if (!context.mounted) return;
  var selectedQuantity = quantity;
  final selectedAddress = s.address == null ? '' : field(s.address!, 'id');
  final selectedEpoch = s.epoch;
  final cart = await s.api.cart();
  if (!context.mounted || selectedEpoch != s.epoch) return;
  final listingId = field(o, 'id');
  final existing = cartItems(
    cart,
  ).where((item) => item['listingId'] == listingId);
  final updating = existing.isNotEmpty;
  if (updating) {
    final previousQuantity = field(existing.first, 'quantity');
    final unit = field(o, 'unitCode');
    final total = await showModalBottomSheet<String>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      builder: (_) => QuantitySheet({
        ...o,
        'quantity': previousQuantity,
        'displayName': SplyzoLanguageScope.of(context)
            .currentlyInCartLine(previousQuantity, unit),
      }),
    );
    if (total == null || !context.mounted || selectedEpoch != s.epoch) {
      return;
    }
    selectedQuantity = total;
  }
  final current = await _availability(
    s.api,
    listingId,
    selectedAddress,
    selectedQuantity,
  );
  if (!context.mounted || selectedEpoch != s.epoch) return;
  if ((s.address == null ? '' : field(s.address!, 'id')) != selectedAddress) {
    throw const CustomerProblem.of(
      CustomerProblemKind.deliveryAddressChangedPleaseCheckAgain,
    );
  }
  if (current['legacy'] != true && current['canAdd'] != true) {
    throw CustomerProblem(
      current['addressRequired'] == true
          ? SplyzoLanguageScope.of(context).chooseDeliveryAddressFirst
          : current['deliveryMode'] == 'FREIGHT_QUOTE'
              ? SplyzoLanguageScope.of(context).requestSupplierQuotationDelivery
              : SplyzoLanguageScope.of(
                  context,
                ).quantityAvailableDirectDeliveryCheckStock,
    );
  }
  await s.api.setLine(
    listingId,
    selectedQuantity,
    cartVersion(cart),
    addressId: selectedAddress,
  );
  if (context.mounted) {
    notice(
      context,
      updating
          ? SplyzoLanguageScope.of(context).cartQuantityUpdated
          : SplyzoLanguageScope.of(context).addedCart,
    );
    push(context, const CartPage());
  }
}

class OfferCard extends StatefulWidget {
  const OfferCard(
    this.offer, {
    super.key,
    this.product,
    this.initialQuantity,
    this.hideAddButton = false,
    this.onQuantityChanged,
    this.restoredQuantity,
  });
  final Data offer;
  final Data? product;
  final String? initialQuantity;
  final bool hideAddButton;
  final bool? restoredQuantity;
  final ValueChanged<String>? onQuantityChanged;
  @override
  State<OfferCard> createState() => _OfferCardState();
}

Future<Data> _availability(
  CustomerApi api,
  String listingId,
  String addressId,
  String quantity,
) async {
  if (!await api.supports('catalog.offer-availability')) {
    return {'legacy': true};
  }
  if (addressId.isEmpty) return {'addressRequired': true};
  return api.offerAvailability(listingId, addressId, quantity);
}

class _OfferCardState extends State<OfferCard> {
  late String quantity;
  String? availabilityKey;
  Future<Data>? availability;
  @override
  void initState() {
    super.initState();
    quantity =
        widget.initialQuantity ?? field(widget.offer, 'minOrderQty', '1');
  }

  void _changeQuantity(String value) {
    setState(() => quantity = value);
    widget.onQuantityChanged?.call(value);
  }

  @override
  Widget build(BuildContext context) {
    final o = widget.offer;
    final s = CustomerScope.of(context);
    final addressId = s.address == null ? '' : field(s.address!, 'id');
    final key = '${s.addressScope}|${field(o, 'id')}|$quantity';
    if (key != availabilityKey) {
      availabilityKey = key;
      availability = _availability(s.api, field(o, 'id'), addressId, quantity);
    }
    return Panel(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Icon(Icons.storefront_outlined, size: 20, color: green),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  field(
                    o,
                    'supplierName',
                    SplyzoLanguageScope.of(context).approvedSupplier,
                  ),
                  style: const TextStyle(fontWeight: FontWeight.w700),
                ),
              ),
              IconButton(
                tooltip: SplyzoLanguageScope.of(context).saveOffer,
                onPressed: () async {
                  try {
                    if (!s.signedIn) await s.signIn();
                    if (!s.signedIn) return;
                    await s.api.call(
                      '/api/v2/me/wishlist/${o['id']}',
                      method: 'PUT',
                      body: {},
                    );
                    if (context.mounted) {
                      notice(context, context.splyzo.savedToYourWishlist);
                    }
                  } catch (e) {
                    if (context.mounted) {
                      notice(
                        context,
                        e is CustomerProblem
                            ? e.localizedMessage(context.splyzo)
                            : context.splyzo.unableToSaveThisOffer,
                      );
                    }
                  }
                },
                icon: const Icon(Icons.favorite_border_rounded, size: 20),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Text(
            '${price(o['unitPrice'], SplyzoLanguageScope.of(context))} / ${o['unitCode']}',
            style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w800),
          ),
          const SizedBox(height: 7),
          Text(
            SplyzoLanguageScope.of(context).minimumIncrementsLine(
              o['minOrderQty'],
              o['unitCode'],
              o['stepQty'],
            ),
            style: const TextStyle(fontSize: 11, color: muted),
          ),
          if (o['deliveryFeePaise'] != null)
            Text(
              '${SplyzoLanguageScope.of(context).deliveryFee}: ${money(o['deliveryFeePaise'])}',
              style: const TextStyle(fontSize: 11, color: muted),
            ),
          if (o['minimumPaise'] != null && o['minimumPaise'].toString() != '0')
            Text(
              '${SplyzoLanguageScope.of(context).minimumOrder}: ${money(o['minimumPaise'])}',
              style: const TextStyle(fontSize: 11, color: muted),
            ),
          if (o['taxInclusive'] is bool)
            Text(
              o['taxInclusive'] == true
                  ? SplyzoLanguageScope.of(context).taxIncluded
                  : SplyzoLanguageScope.of(context).taxCalculatedCheckout,
              style: const TextStyle(fontSize: 11, color: muted),
            ),
          if (rows(o['priceTiers']).isNotEmpty) ...[
            const SizedBox(height: 10),
            ...rows(o['priceTiers']).map(
              (t) => Text(
                SplyzoLanguageScope.of(context).unitLine(
                  t['minQty'],
                  o['unitCode'],
                  price(t['pricePerUnit'], SplyzoLanguageScope.of(context)),
                ),
                style: const TextStyle(fontSize: 11, color: green),
              ),
            ),
          ],
          const SizedBox(height: 12),
          if (widget.restoredQuantity ?? (widget.initialQuantity != null))
            Text(
              SplyzoLanguageScope.of(
                context,
              ).selectedQuantityWasRestoredReviewSupplier,
            ),
          OfferReturnTerms(field(o, 'id'), key: ValueKey(field(o, 'id'))),
          const SizedBox(height: 12),
          FutureBuilder<Data>(
            future: availability,
            builder: (context, snapshot) {
              if (snapshot.connectionState != ConnectionState.done) {
                return Text(
                  SplyzoLanguageScope.of(context).checkingStockDelivery,
                );
              }
              if (snapshot.hasError) {
                return TextButton(
                  onPressed: () => setState(() => availabilityKey = null),
                  child: Text(
                    SplyzoLanguageScope.of(
                      context,
                    ).couldCheckAvailabilityTryAgain,
                  ),
                );
              }
              final data = snapshot.data ?? {};
              if (data['legacy'] == true) {
                return Text(
                  SplyzoLanguageScope.of(context).deliveryConfirmedCheckout,
                );
              }
              if (data['addressRequired'] == true) {
                return TextButton(
                  onPressed: () => push(context, const AddressesPage()),
                  child: Text(
                    SplyzoLanguageScope.of(
                      context,
                    ).chooseDeliveryAddressCheckAvailability,
                  ),
                );
              }
              final opening = DateTime.tryParse(field(data, 'nextOpening'));
              return Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(switch (data['stockStatus']) {
                    'SUFFICIENT' => SplyzoLanguageScope.of(
                        context,
                      ).stockQuantity,
                    'OUT_OF_STOCK' => SplyzoLanguageScope.of(
                        context,
                      ).enoughStock,
                    _ => SplyzoLanguageScope.of(context).stockVerified,
                  }),
                  Text(switch (data['storeStatus']) {
                    'OPEN' => SplyzoLanguageScope.of(context).openNow,
                    'CLOSED' => SplyzoLanguageScope.of(context).storeClosed,
                    _ => SplyzoLanguageScope.of(context).openingHoursVerified,
                  }),
                  if (opening != null)
                    Text(
                      SplyzoLanguageScope.of(
                        context,
                      ).opensLine(opening.toLocal()),
                    ),
                  Text(switch (data['serviceability']) {
                    'SERVICEABLE' => SplyzoLanguageScope.of(
                        context,
                      ).deliversSelectedAddress,
                    'NOT_SERVICEABLE' => SplyzoLanguageScope.of(
                        context,
                      ).deliverSelectedAddress,
                    _ => SplyzoLanguageScope.of(context).deliveryAreaVerified,
                  }),
                  if (data['deliveryMode'] == 'FREIGHT_QUOTE')
                    Text(
                      SplyzoLanguageScope.of(
                        context,
                      ).askSupplierDeliveryQuotation,
                    ),
                  Text(
                    SplyzoLanguageScope.of(
                      context,
                    ).deliveryTimeMustConfirmedSupplier,
                  ),
                  TextButton(
                    onPressed: () => setState(() => availabilityKey = null),
                    child: Text(
                      SplyzoLanguageScope.of(context).checkAgain,
                    ),
                  ),
                ],
              );
            },
          ),
          const SizedBox(height: 18),
          Wrap(
            spacing: 12,
            runSpacing: 12,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Container(
                decoration: BoxDecoration(
                  border: Border.all(color: line),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    IconButton(
                      tooltip: SplyzoLanguageScope.of(
                        context,
                      ).decreaseQuantity2,
                      onPressed: () => _changeQuantity(
                        quantityStep(
                          quantity,
                          field(o, 'minOrderQty', '1'),
                          field(o, 'stepQty', '1'),
                          o['maxOrderQty']?.toString(),
                          -1,
                        ),
                      ),
                      icon: const Icon(Icons.remove, size: 18),
                    ),
                    TextButton(
                      onPressed: () async {
                        final value = await showModalBottomSheet<String>(
                          context: context,
                          showDragHandle: true,
                          isScrollControlled: true,
                          builder: (_) => QuantitySheet({
                            ...o,
                            'quantity': quantity,
                            'displayName': field(
                              o,
                              'productName',
                              SplyzoLanguageScope.of(context).material,
                            ),
                          }),
                        );
                        if (mounted && value != null) {
                          _changeQuantity(value);
                        }
                      },
                      child: Text(quantity),
                    ),
                    IconButton(
                      tooltip: SplyzoLanguageScope.of(
                        context,
                      ).increaseQuantity2,
                      onPressed: () => _changeQuantity(
                        quantityStep(
                          quantity,
                          field(o, 'minOrderQty', '1'),
                          field(o, 'stepQty', '1'),
                          o['maxOrderQty']?.toString(),
                          1,
                        ),
                      ),
                      icon: const Icon(Icons.add, size: 18),
                    ),
                  ],
                ),
              ),
              if (!widget.hideAddButton)
                ActionButton(
                  SplyzoLanguageScope.of(context).addToCart,
                  () => _addOfferToCart(context, o, widget.product, quantity),
                  icon: Icons.shopping_bag_outlined,
                ),
            ],
          ),
        ],
      ),
    );
  }
}

class SupplierStrip extends StatefulWidget {
  const SupplierStrip({super.key});
  @override
  State<SupplierStrip> createState() => _SupplierStripState();
}

class _SupplierStripState extends State<SupplierStrip> {
  Future<CustomerPage>? future;
  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    future ??= CustomerScope.of(
      context,
    ).api.pageOf('/api/v2/catalog/suppliers', authenticated: false);
  }

  @override
  Widget build(BuildContext c) => FutureBuilder<CustomerPage>(
        future: future,
        builder: (c, s) {
          if (s.connectionState != ConnectionState.done) {
            return const SizedBox(
              height: 70,
              child: Center(child: CircularProgressIndicator()),
            );
          }
          if (s.hasError) {
            return Text(
              SplyzoLanguageScope.of(
                context,
              ).supplierDirectoryTemporarilyUnavailable,
              style: const TextStyle(color: muted, fontSize: 12),
            );
          }
          final list = s.data!.items;
          if (list.isEmpty && !s.data!.capped) {
            return Text(
              SplyzoLanguageScope.of(
                context,
              ).supplierStorefrontsAppearMaterialsBecomeAvailable,
              style: const TextStyle(color: muted, fontSize: 12),
            );
          }
          if (list.isEmpty) return const MoreItemsDisclosure();
          return Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              SizedBox(
                height: 112 + MediaQuery.textScalerOf(c).scale(72),
                child: ListView.separated(
                  scrollDirection: Axis.horizontal,
                  itemCount: list.length,
                  separatorBuilder: (_, i) => const SizedBox(width: 10),
                  itemBuilder: (c, i) {
                    final p = list[i];
                    return SizedBox(
                      width: 140 +
                          30 *
                              (MediaQuery.textScalerOf(c).scale(12) / 12)
                                  .clamp(1.0, 2.0),
                      child: Material(
                        color: Colors.white,
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(18),
                          side: const BorderSide(color: line),
                        ),
                        child: InkWell(
                          borderRadius: BorderRadius.circular(18),
                          onTap: () => push(
                            c,
                            CatalogPage(
                              supplier: field(p, 'id'),
                              supplierName: field(p, 'displayName'),
                            ),
                          ),
                          child: Padding(
                            padding: const EdgeInsets.all(15),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                SupplierMaterialThumbnail(p, size: 60),
                                const SizedBox(height: 8),
                                Text(
                                  field(p, 'displayName'),
                                  maxLines: 2,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(
                                    fontWeight: FontWeight.w700,
                                    fontSize: 12,
                                  ),
                                ),
                                const Spacer(),
                                Text(
                                  SplyzoLanguageScope.of(context).viewMaterials,
                                  style: const TextStyle(
                                      fontSize: 10, color: muted),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                    );
                  },
                ),
              ),
              MoreItemsDisclosure(show: s.data!.capped),
            ],
          );
        },
      );
}

class SimilarMaterials extends StatefulWidget {
  const SimilarMaterials({super.key, required this.productId});
  final String productId;

  @override
  State<SimilarMaterials> createState() => _SimilarMaterialsState();
}

class _SimilarMaterialsState extends State<SimilarMaterials> {
  Future<CustomerPage>? request;
  String? cursor;
  final previous = <String?>[];
  String? _scopeKey;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    // Card prices/offers are address-scoped; an address change must drop
    // the old page and its pagination instead of keeping stale cards.
    final key = '${CustomerScope.of(context).addressScope}|${widget.productId}';
    if (_scopeKey != key) {
      _scopeKey = key;
      cursor = null;
      previous.clear();
      request = load();
    }
  }

  Future<CustomerPage> load() async {
    final scope = CustomerScope.of(context);
    final addressId =
        scope.signedIn ? (scope.address?['id'])?.toString() : null;
    return scope.api.similarProducts(
      widget.productId,
      addressId: addressId,
      cursor: cursor,
    );
  }

  void reload() {
    final next = load();
    setState(() {
      request = next;
    });
  }

  @override
  Widget build(BuildContext context) => FutureBuilder<CustomerPage>(
        key: ValueKey(_scopeKey),
        future: request,
        builder: (context, snapshot) {
          if (snapshot.connectionState != ConnectionState.done) {
            return Padding(
              padding: const EdgeInsets.all(12),
              child: Text(
                  SplyzoLanguageScope.of(context).checkingSimilarMaterials),
            );
          }
          if (snapshot.hasError) {
            return TextButton(
              onPressed: reload,
              child: Text(
                SplyzoLanguageScope.of(context)
                    .couldLoadSimilarMaterialsTryAgain,
              ),
            );
          }
          final pageData = snapshot.data!;
          final repeatedCursor = pageData.nextCursor != null &&
              (pageData.nextCursor == cursor ||
                  previous.contains(pageData.nextCursor));
          final capped = pageData.capped || repeatedCursor;
          final products =
              pageData.items.where((p) => p['id'] != widget.productId).toList();
          if (products.isEmpty && previous.isEmpty && !capped) {
            return const SizedBox.shrink();
          }
          return Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Section(SplyzoLanguageScope.of(context).similarProducts),
              Text(
                SplyzoLanguageScope.of(
                  context,
                ).pricesDeliveryCheckedAddressChooseOffer,
              ),
              if (products.isNotEmpty)
                Builder(builder: (context) {
                  final scale =
                      (MediaQuery.textScalerOf(context).scale(12) / 12)
                          .clamp(1.0, 2.5);
                  final width = 132 + 24 * scale;
                  return SizedBox(
                    // Photo (width/1.28) plus scaled category/name/
                    // price text and the 48px ADD row, so large text
                    // and Hindi labels do not clip the ADD row.
                    height: (width - 14) / 1.28 + 135 * scale + 60,
                    child: ListView.separated(
                      key: const Key('similar-materials-rail'),
                      scrollDirection: Axis.horizontal,
                      itemCount: products.length,
                      separatorBuilder: (_, __) => const SizedBox(width: 10),
                      itemBuilder: (_, index) => SizedBox(
                        width: width,
                        child: ProductCard(products[index], compact: true),
                      ),
                    ),
                  );
                })
              else if (!capped)
                Text(SplyzoLanguageScope.of(context).moreSimilarMaterials),
              if (previous.isNotEmpty)
                TextButton(
                  onPressed: () {
                    cursor = previous.removeLast();
                    reload();
                  },
                  child: Text(
                    SplyzoLanguageScope.of(context).previousSimilarMaterials,
                  ),
                ),
              MoreItemsDisclosure(show: capped),
              if (pageData.nextCursor != null && !repeatedCursor)
                TextButton(
                  onPressed: () {
                    previous.add(cursor);
                    cursor = pageData.nextCursor;
                    reload();
                  },
                  child: Text(
                    SplyzoLanguageScope.of(context).moreSimilarMaterials2,
                  ),
                ),
            ],
          );
        },
      );
}
