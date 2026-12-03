import 'package:material_ui/material_ui.dart';

import '../data/mock_data.dart';
import '../design/subberry_theme.dart';

class BerryMark extends StatelessWidget {
  const BerryMark({super.key, this.size = 34, this.light = false});

  final double size;
  final bool light;

  @override
  Widget build(BuildContext context) {
    final berry = light ? Colors.white : SubberryColors.berry;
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
                  color: SubberryColors.mint,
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
      boxShadow: [
        BoxShadow(
          color: Colors.black.withValues(alpha: .08),
          blurRadius: 4,
          offset: const Offset(0, 2),
        ),
      ],
    ),
  );
}

class BrandLockup extends StatelessWidget {
  const BrandLockup({super.key, this.light = false, this.compact = false});

  final bool light;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        BerryMark(size: compact ? 28 : 34, light: light),
        const SizedBox(width: 8),
        Text(
          'subberry',
          style: TextStyle(
            color: light ? Colors.white : SubberryColors.aubergine,
            fontSize: compact ? 19 : 22,
            fontWeight: FontWeight.w800,
            letterSpacing: -1,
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
                foregroundColor: SubberryColors.berry,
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
          color: SubberryColors.berry,
          size: 22,
        ),
        suffixIcon: Container(
          margin: const EdgeInsets.all(8),
          decoration: BoxDecoration(
            color: SubberryColors.lavender,
            borderRadius: BorderRadius.circular(10),
          ),
          child: IconButton(
            tooltip: 'Filter businesses',
            onPressed: onFilterTap,
            padding: EdgeInsets.zero,
            icon: const Icon(
              Icons.tune_rounded,
              size: 17,
              color: SubberryColors.berry,
            ),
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
      borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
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
                  selected: selected,
                  showCheckmark: false,
                  selectedColor: SubberryColors.lavender,
                  side: BorderSide(
                    color: selected
                        ? SubberryColors.berry
                        : SubberryColors.line,
                  ),
                  labelStyle: TextStyle(
                    color: selected ? SubberryColors.berry : SubberryColors.ink,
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
              child: Icon(
                category.icon,
                color: SubberryColors.aubergine,
                size: 24,
              ),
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
        borderRadius: BorderRadius.circular(21),
        child: Container(
          decoration: BoxDecoration(
            color: SubberryColors.paper,
            borderRadius: BorderRadius.circular(21),
            boxShadow: [
              BoxShadow(
                color: SubberryColors.aubergine.withValues(alpha: .06),
                blurRadius: 18,
                offset: const Offset(0, 6),
              ),
            ],
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              BusinessPhoto(
                business: business,
                height: 142,
                radius: const BorderRadius.vertical(top: Radius.circular(21)),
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
                          color: Color(0xFFE7B65F),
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

class BusinessListTile extends StatelessWidget {
  const BusinessListTile({super.key, required this.business, this.onTap});

  final Business business;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: SubberryColors.paper,
      borderRadius: BorderRadius.circular(18),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(18),
        child: Padding(
          padding: const EdgeInsets.all(11),
          child: Row(
            children: [
              Container(
                width: 48,
                height: 48,
                decoration: BoxDecoration(
                  color: SubberryColors.lavender,
                  borderRadius: BorderRadius.circular(13),
                ),
                child: Icon(
                  business.icon,
                  color: SubberryColors.berry,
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
                        color: SubberryColors.berry,
                        fontSize: 11,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ],
                ),
              ),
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
    required this.badge,
    required this.onTap,
    this.onChoosePlan,
    this.planActionLabel = 'View Plans',
    this.showMemberBenefits = false,
  });

  final Business business;
  final String badge;
  final VoidCallback onTap;
  final VoidCallback? onChoosePlan;
  final String planActionLabel;
  final bool showMemberBenefits;

  @override
  Widget build(BuildContext context) {
    final price = business.startingMembershipPriceLabel;
    final cardHeight = onChoosePlan == null ? 137.0 : 151.0;
    return Material(
      color: SubberryColors.paper,
      borderRadius: BorderRadius.circular(20),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(20),
        child: Container(
          height: cardHeight,
          padding: const EdgeInsets.all(13),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(20),
            border: Border.all(color: SubberryColors.line),
            boxShadow: [
              BoxShadow(
                color: SubberryColors.aubergine.withValues(alpha: .045),
                blurRadius: 13,
                offset: const Offset(0, 5),
              ),
            ],
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 8,
                      vertical: 5,
                    ),
                    decoration: BoxDecoration(
                      color: SubberryColors.lavender,
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: Text(
                      badge,
                      style: const TextStyle(
                        color: SubberryColors.berry,
                        fontSize: 8,
                        fontWeight: FontWeight.w800,
                        letterSpacing: .7,
                      ),
                    ),
                  ),
                  const Spacer(),
                  if (business.rating.isNotEmpty && business.rating != '0.0')
                    Row(
                      children: [
                        const Icon(
                          Icons.star_rounded,
                          color: SubberryColors.gold,
                          size: 13,
                        ),
                        const SizedBox(width: 2),
                        Text(
                          business.rating,
                          style: const TextStyle(
                            color: SubberryColors.ink,
                            fontSize: 9,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ],
                    ),
                ],
              ),
              const SizedBox(height: 7),
              Text(
                business.name,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  color: SubberryColors.ink,
                  fontSize: 15,
                  fontWeight: FontWeight.w700,
                  height: 1.15,
                ),
              ),
              const SizedBox(height: 3),
              Text(
                business.category,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  color: SubberryColors.muted,
                  fontSize: 9,
                  fontWeight: FontWeight.w700,
                  letterSpacing: .35,
                ),
              ),
              if (business.address.trim().isNotEmpty) ...[
                const SizedBox(height: 3),
                Row(
                  children: [
                    const Icon(
                      Icons.location_on_outlined,
                      color: SubberryColors.muted,
                      size: 12,
                    ),
                    const SizedBox(width: 3),
                    Expanded(
                      child: Text(
                        business.address,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          color: SubberryColors.muted,
                          fontSize: 8,
                        ),
                      ),
                    ),
                  ],
                ),
              ],
              const Spacer(),
              Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        if (price != null)
                          Text(
                            'From $price',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              color: SubberryColors.aubergine,
                              fontSize: 10,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        Text(
                          showMemberBenefits
                              ? 'Eligible discounts unlocked'
                              : 'Discounts locked',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            color: SubberryColors.berry,
                            fontSize: 8,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ],
                    ),
                  ),
                  if (onChoosePlan != null) ...[
                    const SizedBox(width: 6),
                    SizedBox(
                      height: 30,
                      child: FilledButton.icon(
                        onPressed: onChoosePlan,
                        style: FilledButton.styleFrom(
                          backgroundColor: SubberryColors.aubergine,
                          foregroundColor: Colors.white,
                          padding: const EdgeInsets.symmetric(horizontal: 8),
                          minimumSize: const Size(0, 30),
                          tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                          visualDensity: VisualDensity.compact,
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(9),
                          ),
                        ),
                        icon: const Icon(
                          Icons.card_membership_outlined,
                          size: 13,
                        ),
                        label: Text(
                          planActionLabel,
                          style: const TextStyle(
                            fontSize: 9,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                    ),
                  ] else
                    const Icon(
                      Icons.arrow_forward_rounded,
                      size: 17,
                      color: SubberryColors.berry,
                    ),
                ],
              ),
            ],
          ),
        ),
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
    return SizedBox(
      width: width,
      height: height,
      child: ClipRRect(
        borderRadius: radius,
        child: Stack(
          fit: StackFit.expand,
          children: [
            if (photoUrl.trim().isEmpty)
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
              DecoratedBox(
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                    colors: [
                      Colors.black.withValues(alpha: .18),
                      Colors.transparent,
                      Colors.black.withValues(alpha: .28),
                    ],
                  ),
                ),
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
                      color: SubberryColors.aubergine,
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
                    color: SubberryColors.berry,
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
      color: Colors.white.withValues(alpha: .9),
      size: 34,
    ),
  );
}

class MembershipCard extends StatelessWidget {
  const MembershipCard({super.key, this.onTap});

  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      label: 'Subberry Bloom membership. 1,240 points. 760 points to the next tier.',
      child: Material(
        color: Colors.transparent,
        borderRadius: BorderRadius.circular(24),
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(24),
          child: Container(
            height: 188,
            padding: const EdgeInsets.all(20),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(24),
              gradient: const LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: [
                  Color(0xFF55315D),
                  Color(0xFF2D1938),
                  Color(0xFF23142F),
                ],
              ),
              boxShadow: [
                BoxShadow(
                  color: SubberryColors.berry.withValues(alpha: .22),
                  blurRadius: 24,
                  offset: const Offset(0, 11),
                ),
              ],
            ),
            child: Stack(
              children: [
                Positioned(
                  right: -7,
                  top: -34,
                  child: Container(
                    width: 132,
                    height: 132,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      border: Border.all(
                        color: Colors.white.withValues(alpha: .08),
                        width: 22,
                      ),
                    ),
                  ),
                ),
                Positioned(
                  right: 22,
                  bottom: -64,
                  child: Container(
                    width: 146,
                    height: 146,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      border: Border.all(
                        color: SubberryColors.pink.withValues(alpha: .14),
                        width: 28,
                      ),
                    ),
                  ),
                ),
                Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        const BerryMark(size: 28, light: true),
                        const SizedBox(width: 8),
                        Text(
                          'BLOOM MEMBER',
                          style: TextStyle(
                            color: Colors.white.withValues(alpha: .77),
                            fontSize: 10,
                            fontWeight: FontWeight.w700,
                            letterSpacing: 1.5,
                          ),
                        ),
                        const Spacer(),
                        const Icon(
                          Icons.waves_rounded,
                          color: SubberryColors.gold,
                          size: 18,
                        ),
                        const SizedBox(width: 4),
                        const Text(
                          'TIER 02',
                          style: TextStyle(
                            color: SubberryColors.gold,
                            fontWeight: FontWeight.w700,
                            fontSize: 10,
                            letterSpacing: 1,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 13),
                    const Row(
                      crossAxisAlignment: CrossAxisAlignment.baseline,
                      textBaseline: TextBaseline.alphabetic,
                      children: [
                        Text(
                          '1,240',
                          style: TextStyle(
                            color: Colors.white,
                            fontSize: 34,
                            fontWeight: FontWeight.w700,
                            letterSpacing: -1.5,
                          ),
                        ),
                        SizedBox(width: 7),
                        Text(
                          'points',
                          style: TextStyle(
                            color: SubberryColors.lilac,
                            fontSize: 13,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 12),
                    ClipRRect(
                      borderRadius: BorderRadius.circular(6),
                      child: const LinearProgressIndicator(
                        value: .62,
                        minHeight: 5,
                        backgroundColor: Color(0xFF61466A),
                        valueColor: AlwaysStoppedAnimation(SubberryColors.pink),
                      ),
                    ),
                    const SizedBox(height: 8),
                    Row(
                      children: [
                        Text(
                          '760 points to Violet tier',
                          style: TextStyle(
                            color: Colors.white.withValues(alpha: .73),
                            fontSize: 10,
                          ),
                        ),
                        const Spacer(),
                        const Icon(
                          Icons.arrow_forward_rounded,
                          color: Colors.white,
                          size: 16,
                        ),
                      ],
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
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

  static const _items = [
    (Icons.home_rounded, 'Home'),
    (Icons.search_rounded, 'Search'),
    (Icons.card_membership_rounded, 'Subscriptions'),
    (Icons.receipt_long_rounded, 'Transactions'),
    (Icons.person_rounded, 'Profile'),
  ];

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: BoxDecoration(
        color: SubberryColors.paper,
        boxShadow: [
          BoxShadow(
            color: SubberryColors.aubergine.withValues(alpha: .07),
            blurRadius: 20,
            offset: const Offset(0, -5),
          ),
        ],
      ),
      child: SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(12, 9, 12, 7),
          child: Row(
            children: List.generate(_items.length, (index) {
              final selected = index == selectedIndex;
              final item = _items[index];
              return Expanded(
                child: Semantics(
                  button: true,
                  selected: selected,
                  label: item.$2,
                  child: InkWell(
                    onTap: () => onSelected(index),
                    borderRadius: BorderRadius.circular(16),
                    child: AnimatedContainer(
                      duration: const Duration(milliseconds: 220),
                      curve: Curves.easeOutCubic,
                      margin: const EdgeInsets.symmetric(horizontal: 3),
                      padding: const EdgeInsets.symmetric(vertical: 7),
                      decoration: BoxDecoration(
                        color: selected
                            ? SubberryColors.lavender.withValues(alpha: .72)
                            : Colors.transparent,
                        borderRadius: BorderRadius.circular(16),
                      ),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(
                            item.$1,
                            size: 21,
                            color: selected
                                ? SubberryColors.berry
                                : SubberryColors.muted,
                          ),
                          const SizedBox(height: 3),
                          Text(
                            item.$2,
                            style: TextStyle(
                              color: selected
                                  ? SubberryColors.berry
                                  : SubberryColors.muted,
                              fontSize: 9,
                              fontWeight: selected
                                  ? FontWeight.w700
                                  : FontWeight.w500,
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
    );
  }
}
