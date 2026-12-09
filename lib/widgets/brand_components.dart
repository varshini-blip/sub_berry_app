import 'dart:ui';

import 'package:material_ui/material_ui.dart';

import '../data/mock_data.dart';
import '../design/subberry_theme.dart';

class BerryMark extends StatelessWidget {
  const BerryMark({super.key, this.size = 34, this.light = false});

  final double size;
  final bool light;

  @override
  Widget build(BuildContext context) {
    final berry = light ? Colors.white : SubberryColors.accent;
    return SizedBox(
      width: size,
      height: size,
      child: Stack(
        alignment: Alignment.center,
        children: [
          Positioned(
            left: size * .14,
            top: size * .29,
            child: _berry(size * .38, berry.withValues(alpha: .82)),
          ),
          Positioned(
            right: size * .14,
            top: size * .29,
            child: _berry(size * .38, berry),
          ),
          Positioned(
            left: size * .31,
            bottom: size * .08,
            child: _berry(size * .42, berry.withValues(alpha: .91)),
          ),
          Positioned(
            top: size * .05,
            child: Transform.rotate(
              angle: -.48,
              child: Container(
                width: size * .28,
                height: size * .15,
                decoration: BoxDecoration(
                  color: light ? Colors.white : SubberryColors.action,
                  borderRadius: BorderRadius.only(
                    topLeft: Radius.circular(size),
                    bottomRight: Radius.circular(size),
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _berry(double diameter, Color color) => Container(
    width: diameter,
    height: diameter,
    decoration: BoxDecoration(
      color: color,
      shape: BoxShape.circle,
    ),
  );
}

class BrandLockup extends StatelessWidget {
  const BrandLockup({
    super.key,
    this.light = false,
    this.compact = false,
    this.showMark = true,
    this.scale = 1,
  });

  final bool light;
  final bool compact;
  final bool showMark;
  final double scale;

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (showMark) ...[
          BerryMark(size: (compact ? 28 : 34) * scale, light: light),
          SizedBox(width: 8 * scale),
        ],
        Text(
          'SUBBERRY',
          semanticsLabel: 'Subberry',
          style: TextStyle(
            color: light ? Colors.white : SubberryColors.ink,
            fontFamily: 'Inter',
            fontSize: (compact ? 22 : 26) * scale,
            fontWeight: FontWeight.w700,
            letterSpacing: .3,
            height: 1,
          ),
        ),
      ],
    );
  }
}

class SectionHeading extends StatelessWidget {
  const SectionHeading({
    super.key,
    required this.title,
    this.action,
    this.onAction,
    this.subtitle,
  });

  final String title;
  final String? action;
  final VoidCallback? onAction;
  final String? subtitle;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 14),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(title, style: Theme.of(context).textTheme.titleLarge),
                if (subtitle != null) ...[
                  const SizedBox(height: 3),
                  Text(
                    subtitle!,
                    style: Theme.of(context).textTheme.bodyMedium,
                  ),
                ],
              ],
            ),
          ),
          if (action != null)
            TextButton(
              onPressed: onAction,
              style: TextButton.styleFrom(
                foregroundColor: SubberryColors.action,
                padding: const EdgeInsets.symmetric(horizontal: 0, vertical: 4),
                textStyle: const TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w700,
                ),
              ),
              child: Row(
                children: [
                  Text(action!),
                  const SizedBox(width: 2),
                  const Icon(Icons.arrow_forward_rounded, size: 15),
                ],
              ),
            ),
        ],
      ),
    );
  }
}

class CustomerTabBackground extends StatelessWidget {
  const CustomerTabBackground({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) => DecoratedBox(
    decoration: const BoxDecoration(color: SubberryColors.canvas),
    child: child,
  );
}

class SearchField extends StatelessWidget {
  const SearchField({
    super.key,
    this.controller,
    this.onTap,
    this.onFilterTap,
    this.onChanged,
    this.autofocus = false,
    this.enabled = true,
    this.hintText = 'Find a new favourite...',
  });

  final TextEditingController? controller;
  final VoidCallback? onTap;
  final VoidCallback? onFilterTap;
  final ValueChanged<String>? onChanged;
  final bool autofocus;
  final bool enabled;
  final String hintText;

  @override
  Widget build(BuildContext context) {
    return TextField(
      controller: controller,
      autofocus: autofocus,
      readOnly: !enabled,
      onTap: onTap,
      onChanged: onChanged,
      textInputAction: TextInputAction.search,
      decoration: InputDecoration(
        hintText: hintText,
        prefixIcon: const Icon(
          Icons.search_rounded,
          color: SubberryColors.action,
          size: 22,
        ),
        suffixIcon: IconButton(
          tooltip: 'Filter businesses',
          onPressed: onFilterTap,
          icon: const Icon(
            Icons.tune_outlined,
            size: 20,
            color: SubberryColors.muted,
          ),
        ),
      ),
    );
  }
}

Future<String?> showBusinessFilterSheet(
  BuildContext context, {
  String selectedCategory = 'All',
}) {
  final categories = [
    'All',
    ...businessCategories.map((category) => category.name),
  ];
  return showModalBottomSheet<String>(
    context: context,
    showDragHandle: true,
    backgroundColor: SubberryColors.paper,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(12)),
    ),
    builder: (sheetContext) => SafeArea(
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(20, 8, 20, 24),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Filter businesses',
              style: Theme.of(sheetContext).textTheme.titleLarge,
            ),
            const SizedBox(height: 5),
            const Text(
              'Choose a category to narrow your search.',
              style: TextStyle(color: SubberryColors.muted, fontSize: 12),
            ),
            const SizedBox(height: 16),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: categories.map((category) {
                final selected = category == selectedCategory;
                return ChoiceChip(
                  label: Text(category),
                  avatar: CategoryArtwork(category: category, size: 22),
                  selected: selected,
                  showCheckmark: false,
                  selectedColor: SubberryColors.selection,
                  side: BorderSide(
                    color: selected
                        ? SubberryColors.action
                        : SubberryColors.line,
                  ),
                  labelStyle: TextStyle(
                    color: selected
                        ? SubberryColors.action
                        : SubberryColors.ink,
                    fontSize: 11,
                    fontWeight: FontWeight.w600,
                  ),
                  onSelected: (_) => Navigator.of(sheetContext).pop(category),
                );
              }).toList(),
            ),
          ],
        ),
      ),
    ),
  );
}

class CategoryArtwork extends StatelessWidget {
  const CategoryArtwork({
    super.key,
    required this.category,
    required this.size,
  });

  final String category;
  final double size;

  @override
  Widget build(BuildContext context) {
    final artwork = _categoryArtworkAssets[category];
    if (artwork == null) return const SizedBox.shrink();

    return ClipRRect(
      borderRadius: BorderRadius.circular(size * .24),
      child: Image.asset(
        artwork,
        width: size,
        height: size,
        fit: BoxFit.cover,
        filterQuality: FilterQuality.high,
        excludeFromSemantics: true,
      ),
    );
  }
}

const _categoryArtworkAssets = <String, String>{
  'Pet Care': 'assets/category_photos/pet-care.jpg',
  'Food & Dining': 'assets/category_photos/dining.jpg',
  'Salon & Grooming': 'assets/category_photos/grooming.jpg',
  'Health & Wellness': 'assets/category_photos/wellness.jpg',
  'Retail and Shopping': 'assets/category_photos/shopping.jpg',
  'More': 'assets/category_photos/more.jpg',
  'Cafés': 'assets/category_photos/cafes.jpg',
  'Dining': 'assets/category_photos/dining.jpg',
  'Wellness': 'assets/category_photos/wellness.jpg',
  'Shopping': 'assets/category_photos/shopping.jpg',
  'Fitness': 'assets/category_photos/fitness.jpg',
};

class CategoryTile extends StatelessWidget {
  const CategoryTile({super.key, required this.category, this.onTap});

  final BusinessCategory category;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: 72,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(18),
        child: Column(
          children: [
            Container(
              width: 58,
              height: 58,
              decoration: BoxDecoration(
                color: category.tint.withValues(alpha: .62),
                borderRadius: BorderRadius.circular(19),
              ),
              child: CategoryArtwork(category: category.name, size: 58),
            ),
            const SizedBox(height: 8),
            Text(
              category.name,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                fontSize: 11,
                fontWeight: FontWeight.w600,
                color: SubberryColors.ink,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class FeaturedBusinessCard extends StatelessWidget {
  const FeaturedBusinessCard({
    super.key,
    required this.business,
    required this.width,
    required this.height,
    this.onTap,
  });

  final Business business;
  final double width;
  final double height;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: width,
      height: height,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(SubberryStyles.cardRadius),
        child: Container(
          decoration: SubberryStyles.card,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              BusinessPhoto(
                business: business,
                height: 142,
                radius: const BorderRadius.vertical(
                  top: Radius.circular(SubberryStyles.cardRadius),
                ),
                showOffer: true,
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(13, 11, 13, 13),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            business.name,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              color: SubberryColors.ink,
                              fontSize: 15,
                              fontWeight: FontWeight.w700,
                              letterSpacing: -.2,
                            ),
                          ),
                        ),
                        const Icon(
                          Icons.star_rounded,
                          color: SubberryColors.action,
                          size: 16,
                        ),
                        const SizedBox(width: 2),
                        Text(
                          business.rating,
                          style: const TextStyle(
                            fontSize: 11,
                            fontWeight: FontWeight.w700,
                            color: SubberryColors.ink,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 4),
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            business.category,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              color: SubberryColors.muted,
                              fontSize: 9,
                              fontWeight: FontWeight.w700,
                              letterSpacing: .65,
                            ),
                          ),
                        ),
                        const SizedBox(width: 6),
                        const Icon(
                          Icons.location_on_outlined,
                          size: 12,
                          color: SubberryColors.muted,
                        ),
                        const SizedBox(width: 3),
                        Text(
                          subberryDefaultCity,
                          style: const TextStyle(
                            fontSize: 10,
                            color: SubberryColors.muted,
                          ),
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
}

String? businessLogoAsset(String businessName) {
  final logo = switch (businessName.trim().toLowerCase()) {
    'cream stone' => 'cream-stone',
    'happy paws petcare' => 'happy-paws-petcare',
    'h&m' || 'h & m' => 'h-and-m',
    _ => null,
  };
  return logo == null ? null : 'assets/businesses/$logo.png';
}

class BusinessListTile extends StatelessWidget {
  const BusinessListTile({super.key, required this.business, this.onTap});

  final Business business;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: SubberryColors.paper,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: const BorderSide(color: SubberryColors.line),
      ),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(16),
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Row(
            children: [
              if (businessLogoAsset(business.name) != null)
                BusinessPhoto(
                  business: business,
                  height: 64,
                  width: 64,
                  radius: BorderRadius.circular(13),
                )
              else
                Container(
                  width: 64,
                  height: 64,
                  decoration: BoxDecoration(
                    color: SubberryColors.selection,
                    borderRadius: BorderRadius.circular(13),
                  ),
                  child: Icon(
                    business.icon,
                    color: SubberryColors.action,
                    size: 21,
                  ),
                ),
              const SizedBox(width: 11),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      business.name,
                      style: const TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: 3),
                    Text(
                      '${business.category}  ·  ${business.address.trim().isEmpty ? subberryDefaultCity : business.address}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: 10,
                        color: SubberryColors.muted,
                        letterSpacing: .35,
                      ),
                    ),
                    const SizedBox(height: 7),
                    Text(
                      business.startingMembershipPriceLabel == null
                          ? 'Membership plans'
                          : 'From ${business.startingMembershipPriceLabel}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        color: SubberryColors.action,
                        fontSize: 11,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ],
                ),
              ),
              if (onTap != null)
                const Icon(
                  Icons.arrow_forward_ios_rounded,
                  size: 14,
                  color: SubberryColors.muted,
                ),
            ],
          ),
        ),
      ),
    );
  }
}

class BusinessFeedCard extends StatelessWidget {
  const BusinessFeedCard({
    super.key,
    required this.business,
    this.badge,
    this.onChoosePlan,
    this.planActionLabel = 'View Plans',
    this.showMemberBenefits = false,
  });

  final Business business;
  final String? badge;
  final VoidCallback? onChoosePlan;
  final String planActionLabel;
  final bool showMemberBenefits;

  @override
  Widget build(BuildContext context) {
    final offer = business.offer.trim();
    final offerLabel = offer.isEmpty ? badge : offer;
    final price = business.startingMembershipPriceLabel;
    final rating = double.tryParse(business.rating) ?? 0;
    const metadataStyle = TextStyle(color: SubberryColors.muted, fontSize: 12);

    return Material(
      color: SubberryColors.paper,
      clipBehavior: Clip.antiAlias,
      shape: SubberryStyles.cardShape,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (offerLabel != null)
                Tooltip(
                  message: offerLabel,
                  child: Container(
                    color: SubberryColors.selection,
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 7,
                    ),
                    child: Text(
                      offerLabel,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        color: SubberryColors.action,
                        fontSize: 12,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ),
                ),
              Padding(
                padding: const EdgeInsets.fromLTRB(14, 14, 14, 6),
                child: Row(
                  children: [
                    BusinessPhoto(
                      business: business,
                      height: 78,
                      width: 78,
                      radius: BorderRadius.circular(12),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            business.name,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: Theme.of(context).textTheme.titleLarge,
                          ),
                          const SizedBox(height: 3),
                          Text(business.category, style: metadataStyle),
                          if (business.address.trim().isNotEmpty)
                            Text(
                              business.address,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: metadataStyle,
                            ),
                          if (rating > 0 || price != null)
                            Wrap(
                              spacing: 6,
                              crossAxisAlignment: WrapCrossAlignment.center,
                              children: [
                                if (rating > 0)
                                  Row(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      const Icon(
                                        Icons.star_rounded,
                                        color: SubberryColors.action,
                                        semanticLabel: 'Rating',
                                        size: 14,
                                      ),
                                      const SizedBox(width: 2),
                                      Text(business.rating, style: metadataStyle),
                                    ],
                                  ),
                                if (price != null)
                                  Text('From $price', style: metadataStyle),
                              ],
                            ),
                          const SizedBox(height: 3),
                          Text(
                            showMemberBenefits
                                ? 'Discounts unlocked'
                                : 'Discounts locked',
                            style: metadataStyle.copyWith(
                              color: SubberryColors.action,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          if (onChoosePlan != null)
            Padding(
              padding: const EdgeInsets.fromLTRB(14, 0, 14, 9),
              child: Align(
                alignment: AlignmentDirectional.centerEnd,
                child: FilledButton(
                  onPressed: onChoosePlan,
                  style: FilledButton.styleFrom(
                    backgroundColor: SubberryColors.accent,
                    foregroundColor: SubberryColors.paper,
                    padding: const EdgeInsets.symmetric(
                      horizontal: 18,
                      vertical: 8,
                    ),
                    minimumSize: const Size(0, 36),
                    visualDensity: VisualDensity.standard,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(
                        SubberryStyles.controlRadius,
                      ),
                    ),
                  ),
                  child: Text(
                    planActionLabel,
                    textAlign: TextAlign.center,
                    style: const TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

class BusinessPhoto extends StatelessWidget {
  const BusinessPhoto({
    super.key,
    required this.business,
    required this.height,
    this.width,
    required this.radius,
    this.showOffer = false,
    this.imageUrl,
  });

  final Business business;
  final double height;
  final double? width;
  final BorderRadius radius;
  final bool showOffer;
  final String? imageUrl;

  @override
  Widget build(BuildContext context) {
    final photoUrl = imageUrl ?? business.imageUrl;
    final logoAsset = imageUrl == null
        ? businessLogoAsset(business.name)
        : null;
    return SizedBox(
      width: width,
      height: height,
      child: ClipRRect(
        borderRadius: radius,
        child: Stack(
          fit: StackFit.expand,
          children: [
            if (logoAsset != null)
              Image.asset(
                logoAsset,
                fit: BoxFit.cover,
                excludeFromSemantics: true,
              )
            else if (photoUrl.trim().isEmpty)
              _imagePlaceholder()
            else
              Image.network(
                photoUrl,
                fit: BoxFit.cover,
                errorBuilder: (context, error, stackTrace) =>
                    _imagePlaceholder(),
                loadingBuilder: (context, child, progress) {
                  if (progress == null) return child;
                  return _imagePlaceholder();
                },
              ),
            if (showOffer)
              Positioned(
                left: 10,
                bottom: 10,
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 9,
                    vertical: 6,
                  ),
                  decoration: BoxDecoration(
                    color: Colors.white.withValues(alpha: .94),
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Text(
                    business.offer,
                    style: const TextStyle(
                      fontSize: 9,
                      color: SubberryColors.ink,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
              ),
            if (showOffer)
              Positioned(
                top: 10,
                right: 10,
                child: Container(
                  width: 30,
                  height: 30,
                  decoration: BoxDecoration(
                    color: Colors.white.withValues(alpha: .94),
                    shape: BoxShape.circle,
                  ),
                  child: const Icon(
                    Icons.favorite_border_rounded,
                    size: 16,
                    color: SubberryColors.action,
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }

  Widget _imagePlaceholder() => Container(
    color: business.tint,
    alignment: Alignment.center,
    child: Icon(
      business.icon,
      color: SubberryColors.action,
      size: 34,
    ),
  );
}

class OfferStrip extends StatelessWidget {
  const OfferStrip({super.key, required this.business, this.onTap});

  final Business business;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: BusinessListTile(business: business, onTap: onTap),
    );
  }
}

class SubberryNavigationBar extends StatelessWidget {
  const SubberryNavigationBar({
    super.key,
    required this.selectedIndex,
    required this.onSelected,
  });

  final int selectedIndex;
  final ValueChanged<int> onSelected;
  static const labelFontSize = 10.0;

  static const _items = [
    (Icons.home_outlined, Icons.home_rounded, 'Home'),
    (Icons.search_rounded, Icons.search_rounded, 'Search'),
    (
      Icons.card_membership_outlined,
      Icons.card_membership_rounded,
      'Subscriptions',
    ),
    (Icons.receipt_long_outlined, Icons.receipt_long_rounded, 'Transactions'),
    (Icons.person_outline_rounded, Icons.person_rounded, 'Profile'),
  ];

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      top: false,
      minimum: const EdgeInsets.fromLTRB(20, 0, 20, 12),
      child: SizedBox(
        height: 64,
        child: Center(
          child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 560),
          child: DecoratedBox(
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(44),
              boxShadow: [
                BoxShadow(
                  color: SubberryColors.ink.withValues(alpha: .10),
                  blurRadius: 20,
                  offset: const Offset(0, 8),
                ),
              ],
            ),
            child: ClipRRect(
              borderRadius: BorderRadius.circular(44),
              child: BackdropFilter(
                filter: ImageFilter.blur(sigmaX: 18, sigmaY: 18),
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    color: SubberryColors.paper.withValues(alpha: .82),
                    borderRadius: BorderRadius.circular(44),
                    border: Border.all(
                      color: SubberryColors.paper.withValues(alpha: .72),
                    ),
                  ),
                  child: Material(
                  color: Colors.transparent,
                  child: SizedBox(
                    height: 64,
                    child: Row(
                      children: List.generate(_items.length, (index) {
                        final selected = index == selectedIndex;
                        final item = _items[index];
                        return Expanded(
                          child: Semantics(
                            button: true,
                            selected: selected,
                            label: item.$3,
                            onTap: () => onSelected(index),
                            child: InkWell(
                              onTap: () => onSelected(index),
                              borderRadius: BorderRadius.circular(24),
                              excludeFromSemantics: true,
                              child: Padding(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 2,
                                  vertical: 7,
                                ),
                                child: Column(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    AnimatedContainer(
                                      duration: const Duration(
                                        milliseconds: 240,
                                      ),
                                      curve: Curves.easeOutCubic,
                                      width: 44,
                                      height: 30,
                                      decoration: BoxDecoration(
                                        color: selected
                                            ? SubberryColors.selection
                                            : Colors.transparent,
                                        borderRadius: BorderRadius.circular(
                                          18,
                                        ),
                                      ),
                                      child: Center(
                                        child: AnimatedSwitcher(
                                          duration: const Duration(
                                            milliseconds: 180,
                                          ),
                                          switchInCurve: Curves.easeOutBack,
                                          switchOutCurve: Curves.easeIn,
                                          transitionBuilder:
                                              (child, animation) =>
                                                  ScaleTransition(
                                                    scale: animation,
                                                    child: child,
                                                  ),
                                          child: Icon(
                                            selected ? item.$2 : item.$1,
                                            key: ValueKey(
                                              '${item.$3}-$selected',
                                            ),
                                            size: 21,
                                            weight: 700,
                                            color: selected
                                                ? SubberryColors.action
                                                : SubberryColors.muted,
                                          ),
                                        ),
                                      ),
                                    ),
                                    const SizedBox(height: 3),
                                    ExcludeSemantics(
                                      child: AnimatedDefaultTextStyle(
                                        duration: const Duration(
                                          milliseconds: 180,
                                        ),
                                        curve: Curves.easeOutCubic,
                                        style: TextStyle(
                                          color: selected
                                              ? SubberryColors.action
                                              : SubberryColors.muted,
                                          fontFamily: 'Inter',
                                          fontSize: labelFontSize,
                                          fontWeight: selected
                                              ? FontWeight.w700
                                              : FontWeight.w500,
                                        ),
                                        child: Text(
                                          item.$3,
                                          textAlign: TextAlign.center,
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          ),
                        );
                      }),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
          ),
        ),
      ),
    );
  }
}
