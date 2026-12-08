import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../data/mock_data.dart';
import '../design/subberry_theme.dart';
import '../widgets/brand_components.dart';

class SearchScreen extends StatefulWidget {
  const SearchScreen({
    super.key,
    required this.initialCategory,
    this.businessesStream,
    this.initialQuery,
    this.requestRevision = 0,
  });

  final String? initialCategory;
  final String? initialQuery;
  final int requestRevision;
  final Stream<List<Business>>? businessesStream;

  @override
  State<SearchScreen> createState() => _SearchScreenState();
}

class _SearchScreenState extends State<SearchScreen> {
  late final TextEditingController _controller;
  final _scrollController = ScrollController();
  String _query = '';
  String _category = 'All';
  StreamSubscription<List<Business>>? _businessSubscription;
  List<Business> _liveBusinesses = const [];
  Object? _businessLoadError;
  bool _isLoadingBusinesses = false;

  static const _mockBusinesses = [...featuredBusinesses, ...trendingBusinesses];
  static const _categories = [
    'All',
    'Pet Care',
    'Food & Dining',
    'Salon & Grooming',
    'Health & Wellness',
    'Retail and Shopping',
    'More',
    'Cafés',
    'Dining',
    'Wellness',
    'Shopping',
    'Fitness',
  ];

  @override
  void initState() {
    super.initState();
    _controller = TextEditingController(text: widget.initialQuery ?? '');
    _query = widget.initialQuery ?? '';
    final initial = widget.initialCategory;
    if (initial != null && _categories.contains(initial)) _category = initial;
    _listenToBusinesses(widget.businessesStream);
  }

  @override
  void didUpdateWidget(covariant SearchScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.requestRevision != widget.requestRevision ||
        oldWidget.initialCategory != widget.initialCategory ||
        oldWidget.initialQuery != widget.initialQuery) {
      _query = widget.initialQuery ?? '';
      _controller.text = _query;
      final category = widget.initialCategory;
      _category = category != null && _categories.contains(category)
          ? category
          : 'All';
      if (_scrollController.hasClients) _scrollController.jumpTo(0);
    }
    if (oldWidget.businessesStream != widget.businessesStream) {
      _listenToBusinesses(widget.businessesStream);
    }
  }

  void _listenToBusinesses(Stream<List<Business>>? stream) {
    unawaited(_businessSubscription?.cancel());
    _liveBusinesses = const [];
    _businessLoadError = null;
    _isLoadingBusinesses = stream != null;
    if (stream == null) return;

    _businessSubscription = stream.listen(
      (businesses) {
        if (!mounted) return;
        setState(() {
          _liveBusinesses = businesses;
          _businessLoadError = null;
          _isLoadingBusinesses = false;
        });
      },
      onError: (Object error, StackTrace stackTrace) {
        FlutterError.reportError(
          FlutterErrorDetails(
            exception: error,
            stack: stackTrace,
            library: 'Subberry business search',
          ),
        );
        if (!mounted) return;
        setState(() {
          _businessLoadError = error;
          _isLoadingBusinesses = false;
        });
      },
    );
  }

  @override
  void dispose() {
    unawaited(_businessSubscription?.cancel());
    _controller.dispose();
    _scrollController.dispose();
    super.dispose();
  }

  List<Business> get _allBusinesses =>
      widget.businessesStream == null ? _mockBusinesses : _liveBusinesses;

  List<Business> get _results => _allBusinesses.where((business) {
    final queryMatches =
        _query.isEmpty ||
        '${business.name} ${business.category} ${business.offer}'
            .toLowerCase()
            .contains(_query.toLowerCase());
    final searchableBusiness = '${business.name} ${business.category}'
        .toLowerCase();
    final categoryMatches = switch (_category) {
      'All' => true,
      'More' =>
        !_categoryTerms.entries
            .where((entry) => entry.key != 'More')
            .any((entry) => entry.value.any(searchableBusiness.contains)),
      _ => (_categoryTerms[_category] ?? [_category.toLowerCase()])
          .any(searchableBusiness.contains),
    };
    return queryMatches && categoryMatches;
  }).toList();

  static const _categoryTerms = {
    'Pet Care': ['pet', 'vet', 'veterinary', 'animal'],
    'Food & Dining': [
      'food',
      'dining',
      'restaurant',
      'cafe',
      'café',
      'coffee',
      'matcha',
    ],
    'Salon & Grooming': ['salon', 'grooming', 'barber', 'beauty', 'hair'],
    'Health & Wellness': [
      'health',
      'wellness',
      'clinic',
      'spa',
      'physio',
      'skin',
    ],
    'Retail and Shopping': [
      'retail',
      'shopping',
      'store',
      'shop',
      'flowers',
      'florist',
      'boutique',
    ],
    'Cafés': ['coffee', 'café', 'cafe', 'matcha'],
    'Dining': ['dining', 'italian', 'restaurant', 'trattoria'],
    'Wellness': ['wellness', 'skin', 'spa', 'ritual'],
    'Shopping': ['flowers', 'florist', 'bouquet', 'shop'],
    'Fitness': ['fitness', 'movement', 'studio', 'class'],
  };

  Future<void> _showFilters() async {
    final category = await showBusinessFilterSheet(
      context,
      selectedCategory: _category,
    );
    if (!mounted || category == null) return;
    setState(() => _category = category);
  }

  @override
  Widget build(BuildContext context) {
    final results = _results;
    final chipHeight = (MediaQuery.textScalerOf(context).scale(15) + 23)
        .clamp(38.0, double.infinity)
        .toDouble();
    return CustomerTabBackground(
      child: SafeArea(
        bottom: false,
        child: CustomScrollView(
          controller: _scrollController,
          physics: const BouncingScrollPhysics(),
          slivers: [
            SliverPadding(
              padding: const EdgeInsets.fromLTRB(22, 18, 22, 0),
              sliver: SliverList(
                delegate: SliverChildListDelegate([
                  Text(
                    'Find businesses',
                    style: Theme.of(context).textTheme.headlineLarge
                        ?.copyWith(fontSize: 29),
                  ),
                  const SizedBox(height: 16),
                  SearchField(
                    controller: _controller,
                    autofocus: false,
                    hintText: 'Search businesses',
                    onChanged: (value) => setState(() => _query = value),
                    onFilterTap: _showFilters,
                  ),
                  const SizedBox(height: 18),
                  SizedBox(
                    height: chipHeight,
                    child: ListView.separated(
                      scrollDirection: Axis.horizontal,
                      itemCount: _categories.length,
                      separatorBuilder: (context, index) =>
                          const SizedBox(width: 8),
                      itemBuilder: (context, index) {
                        final category = _categories[index];
                        final selected = category == _category;
                        return ChoiceChip(
                          label: Text(category),
                          avatar: CategoryArtwork(category: category, size: 22),
                          selected: selected,
                          showCheckmark: false,
                          onSelected: (value) =>
                              setState(() => _category = category),
                          backgroundColor: SubberryColors.paper,
                          selectedColor: SubberryColors.selection,
                          side: BorderSide(
                            color: selected
                                ? SubberryColors.action
                                : SubberryColors.line,
                          ),
                          labelStyle: TextStyle(
                            color: SubberryColors.ink,
                            fontSize: 11,
                            fontWeight: FontWeight.w600,
                          ),
                          padding: const EdgeInsets.symmetric(horizontal: 8),
                        );
                      },
                    ),
                  ),
                  const SizedBox(height: 24),
                  SectionHeading(
                    title: _query.isEmpty && _category == 'All'
                        ? 'Explore businesses'
                        : 'Search results',
                    subtitle: '${results.length} places to explore',
                  ),
                ]),
              ),
            ),
            if (_isLoadingBusinesses)
              const SliverFillRemaining(
                hasScrollBody: false,
                child: Center(
                  child: CircularProgressIndicator(
                    color: SubberryColors.action,
                  ),
                ),
              )
            else if (_businessLoadError != null)
              SliverFillRemaining(
                hasScrollBody: false,
                child: Center(
                  child: Padding(
                    padding: const EdgeInsets.all(28),
                    child: Text(
                      'Could not load businesses: $_businessLoadError',
                      textAlign: TextAlign.center,
                      style: const TextStyle(
                        color: SubberryColors.muted,
                        fontSize: 12,
                      ),
                    ),
                  ),
                ),
              )
            else if (results.isEmpty)
              SliverFillRemaining(
                hasScrollBody: false,
                child: _EmptyResults(
                  onClear: () {
                    _controller.clear();
                    setState(() {
                      _query = '';
                      _category = 'All';
                    });
                  },
                ),
              )
            else
              SliverPadding(
                padding: const EdgeInsets.fromLTRB(22, 0, 22, 28),
                sliver: SliverList.separated(
                  itemCount: results.length,
                  separatorBuilder: (context, index) =>
                      const SizedBox(height: 10),
                  itemBuilder: (context, index) =>
                      BusinessListTile(business: results[index]),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class _EmptyResults extends StatelessWidget {
  const _EmptyResults({required this.onClear});

  final VoidCallback onClear;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 34),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Container(
              width: 66,
              height: 66,
              decoration: BoxDecoration(
                color: SubberryColors.selection,
                borderRadius: BorderRadius.circular(22),
              ),
              child: const Icon(
                Icons.search_off_rounded,
                color: SubberryColors.action,
                size: 29,
              ),
            ),
            const SizedBox(height: 15),
            Text(
              'Nothing just yet',
              style: Theme.of(context).textTheme.titleLarge,
            ),
            const SizedBox(height: 6),
            const Text(
              'Try another search or category. Your next favourite is out there.',
              textAlign: TextAlign.center,
              style: TextStyle(
                color: SubberryColors.muted,
                fontSize: 12,
                height: 1.5,
              ),
            ),
            const SizedBox(height: 13),
            TextButton(onPressed: onClear, child: const Text('Clear filters')),
          ],
        ),
      ),
    );
  }
}
