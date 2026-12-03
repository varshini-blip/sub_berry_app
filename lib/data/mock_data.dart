import 'package:material_ui/material_ui.dart';

const subberryDefaultCity = 'Hyderabad';
const subberryDefaultLocation = '$subberryDefaultCity, Telangana, India';

class Business {
  const Business({
    this.id = '',
    required this.name,
    required this.category,
    required this.rating,
    required this.offer,
    required this.imageUrl,
    required this.tint,
    required this.icon,
    this.address = subberryDefaultLocation,
    this.about = 'A neighbourhood favourite with thoughtful details, warm service and something lovely to come back for.',
    this.galleryImageUrls = const [],
    this.openingHours = const {
      'Mon – Fri': '8:00 am – 8:00 pm',
      'Saturday': '9:00 am – 9:00 pm',
      'Sunday': '9:00 am – 6:00 pm',
    },
    this.memberBenefits = const [
      'Earn 5 points for every ₹100 spent',
      'A little birthday treat, on us',
      'Early access to seasonal specials',
    ],
    this.monthlyPrice = 399,
    this.yearlyPrice = 3590,
    this.membershipPlans = const [],
    this.startingPlanPricePaise,
    this.planBenefits = const [],
    this.hasNestedPlans = false,
    this.published = false,
    this.trending = false,
    this.mostUsed = false,
  });

  final String id;
  final String name;
  final String category;
  final String rating;
  final String offer;
  final String imageUrl;
  final Color tint;
  final IconData icon;
  final String address;
  final String about;
  final List<String> galleryImageUrls;
  final Map<String, String> openingHours;
  final List<String> memberBenefits;
  final int monthlyPrice;
  final int yearlyPrice;
  final List<MembershipPlan> membershipPlans;
  final int? startingPlanPricePaise;
  final List<String> planBenefits;
  final bool hasNestedPlans;
  final bool published;
  final bool trending;
  final bool mostUsed;

  String? get startingMembershipPriceLabel {
    if (hasNestedPlans) {
      final pricePaise = startingPlanPricePaise;
      if (pricePaise == null || pricePaise <= 0) return null;
      final wholeRupees = pricePaise ~/ 100;
      final paise = pricePaise % 100;
      return paise == 0
          ? '₹$wholeRupees'
          : '₹$wholeRupees.${paise.toString().padLeft(2, '0')}';
    }
    if (monthlyPrice <= 0 && yearlyPrice <= 0) return null;
    if (monthlyPrice <= 0) return '₹$yearlyPrice/year';
    if (yearlyPrice <= 0 || monthlyPrice <= yearlyPrice) {
      return '₹$monthlyPrice/month';
    }
    return '₹$yearlyPrice/year';
  }

  factory Business.fromFirestore({
    required String id,
    required Map<String, dynamic> data,
    Iterable<Map<String, dynamic>>? plans,
  }) {
    final category = _readString(data['category'], '');
    final rating = data['rating'];
    final planDocuments = plans?.toList(growable: false);
    final publishedPlans = planDocuments
        ?.where(_isEligibleMembershipPlan)
        .toList(growable: false);
    final planPrices = publishedPlans
        ?.where(
          (plan) =>
              plan['pricePaise'] is num && (plan['pricePaise'] as num) > 0,
        )
        .map((plan) => (plan['pricePaise'] as num).toInt())
        .toList(growable: false);
    final planBenefits = publishedPlans
        ?.expand((plan) => _readStringList(plan['benefits']))
        .toSet()
        .toList(growable: false);
    final membershipPlans =
        publishedPlans
            ?.where(
              (plan) =>
                  plan['pricePaise'] is num && (plan['pricePaise'] as num) > 0,
            )
            .map((plan) {
              final billingPeriod = _readString(
                plan['billingPeriod'],
                'Membership',
              ).trim();
              final period = billingPeriod.length > 1
                  ? '${billingPeriod[0].toUpperCase()}'
                        '${billingPeriod.substring(1).toLowerCase()}'
                  : billingPeriod.toUpperCase();
              return MembershipPlan(
                id: _readString(
                  plan['id'],
                  billingPeriod.toLowerCase().replaceAll(RegExp(r'\s+'), '_'),
                ),
                name: _readString(plan['name'], 'Membership plan'),
                period: period,
                duration: _readString(plan['duration'], 'Not specified'),
                price: ((plan['pricePaise'] as num) / 100).round(),
                note: _readString(plan['description'], ''),
                benefits: _readStringList(plan['benefits']),
                recommended: plan['recommended'] == true,
                isTestPlan: plan['testOnly'] == true,
              );
            })
            .toList(growable: false) ??
        const <MembershipPlan>[];
    return Business(
      id: id,
      name: _readString(data['name'], ''),
      category: category,
      rating: rating is num
          ? rating.toStringAsFixed(1)
          : _readString(rating, ''),
      offer: _readString(data['offer'], ''),
      imageUrl: _readString(data['imageUrl'], ''),
      tint: _businessTint(category),
      icon: _businessIcon(category),
      address: _readString(data['address'], ''),
      about: _readString(data['about'], ''),
      galleryImageUrls: _readStringList(data['galleryImageUrls']),
      openingHours: _readStringMap(data['openingHours']),
      memberBenefits: _readStringList(data['memberBenefits']),
      monthlyPrice: _readInt(data['monthlyPriceInr'], 0),
      yearlyPrice: _readInt(data['yearlyPriceInr'], 0),
      membershipPlans: membershipPlans,
      startingPlanPricePaise: planPrices == null || planPrices.isEmpty
          ? null
          : planPrices.reduce((left, right) => left < right ? left : right),
      planBenefits: planBenefits ?? const [],
      hasNestedPlans: planDocuments?.isNotEmpty == true,
      published: data['published'] == true,
      trending: data['trending'] == true,
      mostUsed: data['mostUsed'] == true,
    );
  }

  Map<String, Object?> toFirestore() => {
    'name': name,
    'category': category,
    'rating': double.tryParse(rating) ?? 0,
    'offer': offer,
    'imageUrl': imageUrl,
    'address': address,
    'about': about,
    'galleryImageUrls': galleryImageUrls,
    'openingHours': openingHours,
    'memberBenefits': memberBenefits,
    'monthlyPriceInr': monthlyPrice,
    'yearlyPriceInr': yearlyPrice,
    'published': published,
    'trending': trending,
    'mostUsed': mostUsed,
  };
}

String _readString(Object? value, String fallback) =>
    value is String && value.trim().isNotEmpty ? value.trim() : fallback;

bool _isEligibleMembershipPlan(Map<String, dynamic> plan) {
  final pricePaise = plan['pricePaise'];
  final billingPeriod = plan['billingPeriod'];
  final name = plan['name'];
  return plan['enabled'] == true &&
      plan['currency'] == 'INR' &&
      billingPeriod is String &&
      const {
        'monthly',
        'yearly',
      }.contains(billingPeriod.trim().toLowerCase()) &&
      pricePaise is num &&
      pricePaise.isFinite &&
      pricePaise >= 100 &&
      pricePaise <= 9007199254740991 &&
      pricePaise % 100 == 0 &&
      name is String &&
      name.trim().isNotEmpty;
}

int _readInt(Object? value, int fallback) =>
    value is num ? value.toInt() : fallback;

List<String> _readStringList(Object? value) => value is Iterable
    ? value.whereType<String>().toList(growable: false)
    : const [];

Map<String, String> _readStringMap(Object? value) {
  if (value is! Map) return const {};
  return value.map((key, value) => MapEntry(key.toString(), value.toString()));
}

Color _businessTint(String category) {
  final normalized = category.toLowerCase();
  if (normalized.contains('pet') || normalized.contains('vet')) {
    return const Color(0xFFDCE9DD);
  }
  if (normalized.contains('wellness') || normalized.contains('skin')) {
    return const Color(0xFF8A9B82);
  }
  if (normalized.contains('dining') || normalized.contains('italian')) {
    return const Color(0xFFB36C56);
  }
  if (normalized.contains('fitness') || normalized.contains('movement')) {
    return const Color(0xFFB88C9C);
  }
  if (normalized.contains('flower') || normalized.contains('shop')) {
    return const Color(0xFFBC9CAD);
  }
  return const Color(0xFFB38D71);
}

IconData _businessIcon(String category) {
  final normalized = category.toLowerCase();
  if (normalized.contains('pet') ||
      normalized.contains('vet') ||
      normalized.contains('animal')) {
    return Icons.pets_rounded;
  }
  if (normalized.contains('salon') ||
      normalized.contains('grooming') ||
      normalized.contains('barber')) {
    return Icons.content_cut_rounded;
  }
  if (normalized.contains('wellness') || normalized.contains('skin')) {
    return Icons.spa_rounded;
  }
  if (normalized.contains('dining') || normalized.contains('italian')) {
    return Icons.restaurant_rounded;
  }
  if (normalized.contains('fitness') || normalized.contains('movement')) {
    return Icons.fitness_center_rounded;
  }
  if (normalized.contains('flower') || normalized.contains('shop')) {
    return Icons.shopping_bag_rounded;
  }
  return Icons.coffee_rounded;
}

class MembershipPlan {
  const MembershipPlan({
    required this.id,
    required this.name,
    required this.period,
    required this.duration,
    required this.price,
    required this.note,
    required this.benefits,
    this.recommended = false,
    this.isTestPlan = false,
  });

  final String id;
  final String name;
  final String period;
  final String duration;
  final int price;
  final String note;
  final List<String> benefits;
  final bool recommended;
  final bool isTestPlan;
}

List<MembershipPlan> plansFor(Business business) {
  if (business.hasNestedPlans) return business.membershipPlans;
  return [
    if (business.monthlyPrice > 0)
      MembershipPlan(
        id: 'monthly',
        name: 'The Regular',
        period: 'Monthly',
        duration: '1 month',
        price: business.monthlyPrice,
        note: 'A lovely way to start',
        benefits: business.memberBenefits.take(2).toList(),
      ),
    if (business.yearlyPrice > 0)
      MembershipPlan(
        id: 'yearly',
        name: 'The Local',
        period: 'Yearly',
        duration: '12 months',
        price: business.yearlyPrice,
        note: 'More perks. Better value.',
        benefits: business.memberBenefits,
        recommended: true,
      ),
  ];
}

class BusinessCategory {
  const BusinessCategory(this.name, this.icon, this.tint);

  final String name;
  final IconData icon;
  final Color tint;
}

const businessCategories = <BusinessCategory>[
  BusinessCategory('Pet Care', Icons.pets_rounded, Color(0xFFDCE9DD)),
  BusinessCategory(
    'Food & Dining',
    Icons.restaurant_rounded,
    Color(0xFFF2D6D4),
  ),
  BusinessCategory(
    'Salon & Grooming',
    Icons.content_cut_rounded,
    Color(0xFFE9D9C9),
  ),
  BusinessCategory('Health & Wellness', Icons.spa_rounded, Color(0xFFDCE9DD)),
  BusinessCategory(
    'Retail and Shopping',
    Icons.shopping_bag_rounded,
    Color(0xFFE7DDF0),
  ),
  BusinessCategory('More', Icons.more_horiz_rounded, Color(0xFFE7DDF0)),
  BusinessCategory('Cafés', Icons.coffee_rounded, Color(0xFFE9D9C9)),
  BusinessCategory('Dining', Icons.restaurant_rounded, Color(0xFFF2D6D4)),
  BusinessCategory('Wellness', Icons.spa_rounded, Color(0xFFDCE9DD)),
  BusinessCategory('Shopping', Icons.shopping_bag_rounded, Color(0xFFE7DDF0)),
  BusinessCategory('Fitness', Icons.fitness_center_rounded, Color(0xFFD8E5EC)),
];

const featuredBusinesses = <Business>[
  Business(
    name: 'Oro Coffee House',
    category: 'SPECIALTY COFFEE',
    rating: '4.9',
    offer: '2× points this week',
    imageUrl: 'https://images.unsplash.com/photo-1445116572660-236099ec97a0?auto=format&fit=crop&w=900&q=85',
    tint: Color(0xFFB38D71),
    icon: Icons.coffee_rounded,
    address: subberryDefaultLocation,
    about: 'Slow mornings, carefully sourced beans and the kind of cinnamon bun you think about later. Oro is an independent coffee bar made for lingering.',
    galleryImageUrls: [
      'https://images.unsplash.com/photo-1495474472287-4d71bcdd2085?auto=format&fit=crop&w=1000&q=85',
      'https://images.unsplash.com/photo-1501339847302-ac426a4a7cbb?auto=format&fit=crop&w=1000&q=85',
      'https://images.unsplash.com/photo-1554118811-1e0d58224f24?auto=format&fit=crop&w=1000&q=85',
    ],
    openingHours: {
      'Mon – Fri': '8:00 am – 8:00 pm',
      'Saturday': '8:30 am – 9:00 pm',
      'Sunday': '9:00 am – 6:00 pm',
    },
    memberBenefits: [
      'Earn 5 points for every ₹100 spent',
      'Your 7th coffee is on the house',
      'A complimentary birthday pastry',
    ],
    monthlyPrice: 299,
    yearlyPrice: 2690,
  ),
  Business(
    name: 'Sorella Trattoria',
    category: 'ITALIAN · DINING',
    rating: '4.8',
    offer: 'Free dessert on your 3rd visit',
    imageUrl: 'https://images.unsplash.com/photo-1414235077428-338989a2e8c0?auto=format&fit=crop&w=900&q=85',
    tint: Color(0xFFB36C56),
    icon: Icons.restaurant_rounded,
    address: subberryDefaultLocation,
    about: 'Sorella brings the long-lunch feeling of a neighbourhood trattoria to Hyderabad: handmade pasta, seasonal plates and a table that is always happy to see you.',
    galleryImageUrls: [
      'https://images.unsplash.com/photo-1559339352-11d035aa65de?auto=format&fit=crop&w=1000&q=85',
      'https://images.unsplash.com/photo-1551183053-bf91a1d81141?auto=format&fit=crop&w=1000&q=85',
      'https://images.unsplash.com/photo-1414235077428-338989a2e8c0?auto=format&fit=crop&w=1000&q=85',
    ],
    openingHours: {
      'Mon – Thu': '12:00 pm – 10:30 pm',
      'Friday – Saturday': '12:00 pm – 11:00 pm',
      'Sunday': '12:00 pm – 9:30 pm',
    },
    memberBenefits: [
      'Earn 5 points for every ₹100 spent',
      'A complimentary dessert every 3rd visit',
      'First pick of the chef’s table evenings',
    ],
    monthlyPrice: 499,
    yearlyPrice: 4490,
  ),
  Business(
    name: 'Sunday Ritual',
    category: 'SKIN & WELLNESS',
    rating: '4.9',
    offer: '15% off your first ritual',
    imageUrl: 'https://images.unsplash.com/photo-1540555700478-4be289fbecef?auto=format&fit=crop&w=900&q=85',
    tint: Color(0xFF8A9B82),
    icon: Icons.spa_rounded,
    address: subberryDefaultLocation,
    about: 'A quiet, plant-filled pause from the everyday. Sunday Ritual pairs considered skincare with unhurried rituals and a team that makes you feel right at home.',
    galleryImageUrls: [
      'https://images.unsplash.com/photo-1600334129128-685c5582fd35?auto=format&fit=crop&w=1000&q=85',
      'https://images.unsplash.com/photo-1540555700478-4be289fbecef?auto=format&fit=crop&w=1000&q=85',
      'https://images.unsplash.com/photo-1600334089648-b0d9d3028eb2?auto=format&fit=crop&w=1000&q=85',
    ],
    openingHours: {
      'Mon – Fri': '10:00 am – 8:00 pm',
      'Saturday': '9:00 am – 8:00 pm',
      'Sunday': '10:00 am – 6:00 pm',
    },
    memberBenefits: [
      'Earn 5 points for every ₹100 spent',
      'A complimentary skin ritual every 5th visit',
      '15% off your first treatment',
    ],
    monthlyPrice: 599,
    yearlyPrice: 5390,
  ),
];

const trendingBusinesses = <Business>[
  Business(
    name: 'Maison Matcha',
    category: 'CAFÉ',
    rating: '4.8',
    offer: 'Free matcha after 5 visits',
    imageUrl: 'https://images.unsplash.com/photo-1515823064-d6e0c04616a7?auto=format&fit=crop&w=500&q=80',
    tint: Color(0xFF98A98A),
    icon: Icons.emoji_food_beverage_rounded,
    address: subberryDefaultLocation,
    about: 'A small matcha bar with a big love for slow rituals. Maison Matcha whisks every cup to order and makes room for a little pause in your day.',
    galleryImageUrls: [
      'https://images.unsplash.com/photo-1515823064-d6e0c04616a7?auto=format&fit=crop&w=1000&q=85',
      'https://images.unsplash.com/photo-1544787219-7f47ccb76574?auto=format&fit=crop&w=1000&q=85',
    ],
    memberBenefits: [
      'Earn 5 points for every ₹100 spent',
      'A free matcha after 5 visits',
      'Try new seasonal blends first',
    ],
  ),
  Business(
    name: 'Forme Studio',
    category: 'MOVEMENT',
    rating: '4.9',
    offer: 'Your first class is on us',
    imageUrl: 'https://images.unsplash.com/photo-1518611012118-696072aa579a?auto=format&fit=crop&w=500&q=80',
    tint: Color(0xFFB88C9C),
    icon: Icons.self_improvement_rounded,
    address: subberryDefaultLocation,
    about: 'Small-group movement for real life. Forme Studio blends strength, stretch and a little headspace in a friendly, light-filled studio.',
    galleryImageUrls: [
      'https://images.unsplash.com/photo-1518611012118-696072aa579a?auto=format&fit=crop&w=1000&q=85',
      'https://images.unsplash.com/photo-1517836357463-d25dfeac3438?auto=format&fit=crop&w=1000&q=85',
    ],
    memberBenefits: [
      'Earn 5 points for every ₹100 spent',
      'Your first class is on us',
      'Priority booking for weekend sessions',
    ],
  ),
  Business(
    name: 'Bloom & Wild',
    category: 'FLOWERS',
    rating: '4.7',
    offer: 'Earn 3× points on bouquets',
    imageUrl: 'https://images.unsplash.com/photo-1490750967868-88aa4486c946?auto=format&fit=crop&w=500&q=80',
    tint: Color(0xFFBC9CAD),
    icon: Icons.local_florist_rounded,
    address: subberryDefaultLocation,
    about: 'Seasonal stems, thoughtfully wrapped. Bloom & Wild works with local growers to make everyday moments feel worth celebrating.',
    galleryImageUrls: [
      'https://images.unsplash.com/photo-1490750967868-88aa4486c946?auto=format&fit=crop&w=1000&q=85',
      'https://images.unsplash.com/photo-1525310072745-f49212b5ac6d?auto=format&fit=crop&w=1000&q=85',
    ],
    memberBenefits: [
      'Earn 5 points for every ₹100 spent',
      '3× points on seasonal bouquets',
      'A little arrangement on your birthday',
    ],
  ),
];

final mostUsedBusinesses = <Business>[
  featuredBusinesses[0],
  trendingBusinesses[0],
  featuredBusinesses[1],
];
