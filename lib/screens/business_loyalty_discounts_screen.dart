import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:cloud_functions/cloud_functions.dart';
import 'package:firebase_auth/firebase_auth.dart';

import '../design/subberry_theme.dart';
import '../models/business_management.dart';
import '../services/firestore_repository.dart';
import 'business_module_components.dart';

class BusinessLoyaltyDiscountsScreen extends StatefulWidget {
  const BusinessLoyaltyDiscountsScreen({
    super.key,
    required this.onSwitchToCustomer,
    required this.canManage,
    this.businessId,
    this.openDiscounts = false,
    this.redemptionOnly = false,
  });

  final VoidCallback onSwitchToCustomer;
  final bool canManage;
  final String? businessId;
  final bool openDiscounts;
  final bool redemptionOnly;

  @override
  State<BusinessLoyaltyDiscountsScreen> createState() =>
      _BusinessLoyaltyDiscountsScreenState();
}

class _BusinessLoyaltyDiscountsScreenState
    extends State<BusinessLoyaltyDiscountsScreen> {
  final _discountSearchController = TextEditingController();
  late int _selectedTab = widget.openDiscounts ? 1 : 0;
  final _claimCodeController = TextEditingController();
  final _eligibleAmountController = TextEditingController();
  final _eligibleProductsController = TextEditingController();
  bool _confirmingRedemption = false;
  bool _loadingRedemptions = false;
  bool _loadingBusinessData = true;
  String? _redemptionHistoryError;
  String? _businessDataError;
  String? _discountsError;
  String? _loyaltyError;
  List<FirestoreDocument> _redemptions = const [];
  List<FirestoreDocument> _loyaltyMemberRecords = const [];
  List<BusinessDiscount> _discounts = const [];
  StreamSubscription<List<FirestoreDocument>>? _discountsListener;
  StreamSubscription<List<FirestoreDocument>>? _loyaltyListener;
  String _discountStatus = 'All';

  @override
  void dispose() {
    _discountSearchController.dispose();
    _claimCodeController.dispose();
    _eligibleAmountController.dispose();
    _eligibleProductsController.dispose();
    unawaited(_discountsListener?.cancel());
    unawaited(_loyaltyListener?.cancel());
    super.dispose();
  }

  @override
  void initState() {
    super.initState();
    if (widget.businessId != null && widget.businessId!.isNotEmpty) {
      if (widget.redemptionOnly) {
        _loadingBusinessData = false;
      } else {
        _watchBusinessRecords();
      }
      _loadRedemptions();
    } else {
      _loadingBusinessData = false;
      _businessDataError = 'This account has no business workspace assigned.';
    }
  }

  void _watchBusinessRecords() {
    final id = widget.businessId;
    if (id == null || id.trim().isEmpty) return;
    unawaited(_discountsListener?.cancel());
    unawaited(_loyaltyListener?.cancel());
    setState(() {
      _loadingBusinessData = true;
      _businessDataError = null;
      _discountsError = null;
      _loyaltyError = null;
    });
    var pending = 2;
    void receivedFirstValue() {
      pending--;
      if (pending == 0 && mounted) {
        setState(() => _loadingBusinessData = false);
      }
    }

    _discountsListener = FirestoreRepository.instance
        .watchBusinessDiscounts(id)
        .listen(
          (records) {
            if (!mounted) return;
            setState(() {
              _discounts = records
                  .map(
                    (record) => BusinessDiscount.fromFirestore(
                      id: record.id,
                      data: record.data,
                    ),
                  )
                  .toList(growable: false);
              _discountsError = null;
              _businessDataError = _loyaltyError;
            });
            if (pending > 0) receivedFirstValue();
          },
          onError: (Object error) {
            if (!mounted) return;
            setState(() {
              _loadingBusinessData = false;
              _discountsError = 'Discount records could not be loaded.';
              _businessDataError = _discountsError;
            });
          },
        );
    _loyaltyListener = FirestoreRepository.instance
        .watchBusinessLoyaltyMembers(id)
        .listen(
          (records) {
            if (!mounted) return;
            setState(() {
              _loyaltyMemberRecords = records;
              _loyaltyError = null;
              _businessDataError = _discountsError;
            });
            if (pending > 0) receivedFirstValue();
          },
          onError: (Object error) {
            if (!mounted) return;
            setState(() {
              _loadingBusinessData = false;
              _loyaltyError = 'Loyalty member records could not be loaded.';
              _businessDataError = _loyaltyError;
            });
          },
        );
  }

  Future<void> _loadRedemptions() async {
    if (widget.businessId == null ||
        widget.businessId!.isEmpty ||
        FirebaseAuth.instance.currentUser == null) {
      return;
    }
    setState(() {
      _loadingRedemptions = true;
      _redemptionHistoryError = null;
    });
    try {
      final redemptions = await FirestoreRepository.instance
          .loadBusinessDiscountRedemptions(widget.businessId!);
      if (!mounted) return;
      setState(() {
        _redemptions = redemptions;
        _loadingRedemptions = false;
      });
    } on Object catch (error, stackTrace) {
      FlutterError.reportError(
        FlutterErrorDetails(
          exception: error,
          stack: stackTrace,
          library: 'Subberry business redemption history',
        ),
      );
      if (!mounted) return;
      setState(() {
        _loadingRedemptions = false;
        _redemptionHistoryError = 'Redemption history could not be loaded.';
      });
    }
  }

  List<BusinessDiscount> get _filteredDiscounts {
    final query = _discountSearchController.text.trim().toLowerCase();
    return _discounts.where((discount) {
      final matchesQuery =
          query.isEmpty ||
          discount.name.toLowerCase().contains(query) ||
          discount.description.toLowerCase().contains(query);
      final matchesStatus =
          _discountStatus == 'All' || discount.status.label == _discountStatus;
      return matchesQuery && matchesStatus;
    }).toList();
  }

  Map<String, int> get _actualTierCounts {
    final counts = <String, int>{};
    for (final record in _loyaltyMemberRecords) {
      final tier = (record.data['currentTier'] ?? record.data['tier'])
          ?.toString()
          .trim();
      if (tier == null || tier.isEmpty) continue;
      counts.update(tier, (value) => value + 1, ifAbsent: () => 1);
    }
    return counts;
  }

  LoyaltyMember _loyaltyMember(FirestoreDocument record) {
    final data = record.data;
    final tier = (data['currentTier'] ?? data['tier'] ?? 'Unknown').toString();
    final highestTier = (data['highestTier'] ?? tier).toString();
    final rawSpend = data['spendPaise'] ?? data['qualifyingSpendInr'] ?? 0;
    final spend = rawSpend is num
        ? (data['spendPaise'] is num
              ? (rawSpend / 100).round()
              : rawSpend.round())
        : 0;
    return LoyaltyMember(
      name: (data['displayName'] ?? data['customerName'] ?? record.id)
          .toString(),
      currentTier: tier,
      highestTier: highestTier,
      spend: spend,
      nextTierSpend: 0,
    );
  }

  @override
  Widget build(BuildContext context) {
    if (_loadingBusinessData) {
      return const Center(child: CircularProgressIndicator());
    }
    if (_businessDataError != null) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              BusinessEmptyState(
                title: 'Loyalty data unavailable',
                message: _businessDataError!,
              ),
              TextButton.icon(
                onPressed: _watchBusinessRecords,
                icon: const Icon(Icons.refresh_rounded),
                label: const Text('Retry'),
              ),
            ],
          ),
        ),
      );
    }
    return SingleChildScrollView(
      physics: const BouncingScrollPhysics(),
      padding: const EdgeInsets.fromLTRB(20, 10, 20, 30),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          BusinessPageHeader(
            title: widget.redemptionOnly
                ? 'Automatic Discount Calculation'
                : widget.openDiscounts
                ? 'Admin Discount Settings'
                : 'Loyalty & Discounts',
            subtitle: widget.redemptionOnly
                ? 'Subberry calculates the savings when you verify a customer claim.'
                : 'Manage your loyalty programme and discount offers',
            onSwitchToCustomer: widget.onSwitchToCustomer,
          ),
          const SizedBox(height: 17),
          if (widget.redemptionOnly) ...[
            _verifyCustomerRedemptionCard(),
            const SizedBox(height: 10),
            _redemptionHistory(),
          ] else ...[
            Container(
              padding: const EdgeInsets.all(4),
              decoration: BoxDecoration(
                color: SubberryColors.selection,
                borderRadius: BorderRadius.circular(15),
              ),
              child: Row(
                children: [
                  _tabButton('Loyalty programme', 0),
                  _tabButton('Discounts', 1),
                ],
              ),
            ),
            const SizedBox(height: 17),
            if (_selectedTab == 0) _loyaltyContent() else _discountContent(),
          ],
        ],
      ),
    );
  }

  Widget _tabButton(String label, int index) => Expanded(
    child: Material(
      color: _selectedTab == index ? SubberryColors.paper : Colors.transparent,
      borderRadius: BorderRadius.circular(12),
      child: InkWell(
        borderRadius: BorderRadius.circular(12),
        onTap: () => setState(() => _selectedTab = index),
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 11, horizontal: 5),
          child: Text(
            label,
            textAlign: TextAlign.center,
            style: TextStyle(
              color: _selectedTab == index
                  ? SubberryColors.ink
                  : SubberryColors.muted,
              fontSize: 11,
              fontWeight: FontWeight.w700,
            ),
          ),
        ),
      ),
    ),
  );

  Widget _loyaltyContent() {
    final enrolledCount = _loyaltyMemberRecords.length;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Container(
          padding: const EdgeInsets.all(15),
          decoration: BoxDecoration(
            color: SubberryColors.paper,
            borderRadius: BorderRadius.circular(18),
            border: Border.all(color: SubberryColors.line),
          ),
          child: Row(
            children: [
              Container(
                width: 43,
                height: 43,
                decoration: BoxDecoration(
                  color: SubberryColors.selection,
                  borderRadius: BorderRadius.circular(14),
                ),
                child: const Icon(
                  Icons.workspace_premium_outlined,
                  color: SubberryColors.action,
                ),
              ),
              const SizedBox(width: 11),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Loyalty programme',
                      style: Theme.of(context).textTheme.titleMedium,
                    ),
                    const SizedBox(height: 3),
                    Text(
                      '$enrolledCount recorded loyalty members',
                      style: const TextStyle(
                        color: SubberryColors.muted,
                        fontSize: 10,
                      ),
                    ),
                  ],
                ),
              ),
              const Icon(Icons.info_outline, color: SubberryColors.muted),
            ],
          ),
        ),
        const SizedBox(height: 15),
        BusinessMetricGrid(
          metrics: [
            BusinessMetric(
              'Enrolled customers',
              '$enrolledCount',
              Icons.people_alt_outlined,
            ),
            BusinessMetric(
              'Gold and above',
              '${_loyaltyMemberRecords.where((item) {
                final tier = (item.data['currentTier'] ?? item.data['tier'])?.toString().toLowerCase();
                return tier == 'gold' || tier == 'platinum' || tier == 'diamond';
              }).length}',
              Icons.stars_rounded,
            ),
            BusinessMetric(
              'Recorded redemptions',
              '${_redemptions.length}',
              Icons.redeem_rounded,
            ),
          ],
        ),
        const SizedBox(height: 17),
        const BusinessSectionHeading(
          title: 'Customer distribution by tier',
          subtitle: 'Counts from authorized loyalty-member records',
        ),
        const SizedBox(height: 9),
        _tierDistributionCard(),
        const SizedBox(height: 20),
        const BusinessSectionHeading(
          title: 'Tier configuration',
          subtitle:
              'Thresholds and tier benefits require backend configuration',
        ),
        const SizedBox(height: 9),
        _tierListCard(),
        const SizedBox(height: 19),
        BusinessSectionHeading(
          title: 'Customer loyalty progress',
          subtitle: 'Current and highest achieved tier',
        ),
        const SizedBox(height: 9),
        if (_loyaltyMemberRecords.isEmpty)
          const BusinessEmptyState(
            title: 'No loyalty members yet',
            message:
                'Customer membership records will appear here when available.',
          )
        else
          for (final record in _loyaltyMemberRecords)
            Padding(
              padding: const EdgeInsets.only(bottom: 9),
              child: _LoyaltyProgressCard(member: _loyaltyMember(record)),
            ),
        const SizedBox(height: 10),
        const BusinessEmptyState(
          title: 'Automated tier progression unavailable',
          message: 'Threshold updates, inactivity rules and loyalty recalculation require a trusted backend workflow.',
        ),
      ],
    );
  }

  Widget _tierDistributionCard() => Container(
    padding: const EdgeInsets.all(14),
    decoration: BoxDecoration(
      color: SubberryColors.paper,
      borderRadius: BorderRadius.circular(18),
      border: Border.all(color: SubberryColors.line),
    ),
    child: Column(
      children: [
        if (_loyaltyMemberRecords.isEmpty)
          const Padding(
            padding: EdgeInsets.all(12),
            child: Text(
              'No tier distribution data is available.',
              style: TextStyle(color: SubberryColors.muted, fontSize: 11),
            ),
          ),
        for (final tier in _actualTierCounts.entries)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 5),
            child: Row(
              children: [
                SizedBox(
                  width: 66,
                  child: Text(
                    tier.key,
                    style: const TextStyle(
                      color: SubberryColors.ink,
                      fontSize: 10,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
                Expanded(
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(8),
                    child: LinearProgressIndicator(
                      value: _loyaltyMemberRecords.isEmpty
                          ? 0
                          : tier.value / _loyaltyMemberRecords.length,
                      minHeight: 6,
                      backgroundColor: SubberryColors.selection,
                      color: SubberryColors.action,
                    ),
                  ),
                ),
                SizedBox(
                  width: 42,
                  child: Text(
                    tier.value.toString(),
                    textAlign: TextAlign.end,
                    style: const TextStyle(
                      color: SubberryColors.muted,
                      fontSize: 10,
                    ),
                  ),
                ),
              ],
            ),
          ),
      ],
    ),
  );

  Widget _tierListCard() => const BusinessEmptyState(
    title: 'No tier definitions configured',
    message: 'The current Firestore schema stores member tier labels but has no business-editable tier thresholds or discount rules.',
  );

  Widget _discountContent() {
    final filtered = _filteredDiscounts;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        BusinessMetricGrid(
          metrics: [
            BusinessMetric(
              'Active discounts',
              '${_discounts.where((item) => item.status == DiscountStatus.active).length}',
              Icons.local_offer_outlined,
            ),
            BusinessMetric(
              'Scheduled',
              '${_discounts.where((item) => item.status == DiscountStatus.scheduled).length}',
              Icons.event_available_outlined,
            ),
            BusinessMetric(
              'Expired',
              '${_discounts.where((item) => item.status == DiscountStatus.expired).length}',
              Icons.history_rounded,
            ),
            BusinessMetric(
              'Redemptions',
              '${_discounts.fold<int>(0, (total, item) => total + item.redemptions)}',
              Icons.redeem_rounded,
              note: 'All discounts',
            ),
          ],
        ),
        const SizedBox(height: 20),
        BusinessSectionHeading(
          title: 'Discounts',
          subtitle: 'Create offers for products, branches and member tiers',
          action: widget.canManage ? 'Add discount' : null,
          onAction: widget.canManage ? _editDiscount : null,
        ),
        const SizedBox(height: 10),
        TextField(
          controller: _discountSearchController,
          onChanged: (_) => setState(() {}),
          decoration: businessInputDecoration(
            'Search discounts',
            hint: 'Discount name or description',
            prefixIcon: const Icon(Icons.search_rounded),
          ),
        ),
        const SizedBox(height: 9),
        DropdownButtonFormField<String>(
          initialValue: _discountStatus,
          isExpanded: true,
          decoration: businessInputDecoration('Discount status'),
          items:
              ['All', for (final status in DiscountStatus.values) status.label]
                  .map(
                    (value) =>
                        DropdownMenuItem(value: value, child: Text(value)),
                  )
                  .toList(),
          onChanged: (value) =>
              setState(() => _discountStatus = value ?? 'All'),
        ),
        const SizedBox(height: 12),
        if (filtered.isEmpty)
          const BusinessEmptyState(
            title: 'No discounts found',
            message: 'Try another search or choose a different status.',
          )
        else
          for (var index = 0; index < filtered.length; index++)
            Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: _DiscountCard(
                discount: filtered[index],
                canManage: widget.canManage,
                onEdit: () => _editDiscount(filtered[index]),
                onToggle: () => _toggleDiscount(filtered[index]),
              ),
            ),
        const SizedBox(height: 17),
        _verifyCustomerRedemptionCard(),
        const SizedBox(height: 10),
        _redemptionHistory(),
      ],
    );
  }

  Widget _verifyCustomerRedemptionCard() => Container(
    padding: const EdgeInsets.all(15),
    decoration: BoxDecoration(
      color: SubberryColors.paper,
      borderRadius: BorderRadius.circular(18),
      border: Border.all(color: SubberryColors.line),
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          'Verify customer claim',
          style: Theme.of(context).textTheme.titleMedium,
        ),
        const SizedBox(height: 5),
        const Text(
          'Confirm the eligible purchase before using a one-time customer code.',
          style: TextStyle(color: SubberryColors.muted, fontSize: 10),
        ),
        const SizedBox(height: 12),
        TextField(
          controller: _claimCodeController,
          textCapitalization: TextCapitalization.characters,
          decoration: businessInputDecoration(
            'Customer claim code',
            hint: 'Enter the code shown in the customer app',
          ),
        ),
        const SizedBox(height: 9),
        TextField(
          controller: _eligibleAmountController,
          keyboardType: TextInputType.number,
          decoration: businessInputDecoration(
            'Eligible purchase amount (₹)',
            hint: 'Enter the amount for eligible items',
          ),
        ),
        const SizedBox(height: 9),
        TextField(
          controller: _eligibleProductsController,
          decoration: businessInputDecoration(
            'Eligible products or services',
            hint: 'Separate values with commas',
          ),
        ),
        const SizedBox(height: 9),
        const ListTile(
          contentPadding: EdgeInsets.zero,
          leading: Icon(Icons.location_city_rounded),
          title: Text('Branch'),
          subtitle: Text('Hyderabad'),
        ),
        const SizedBox(height: 12),
        SizedBox(
          width: double.infinity,
          child: FilledButton(
            onPressed: _confirmingRedemption ? null : _confirmRedemption,
            child: _confirmingRedemption
                ? const SizedBox(
                    width: 18,
                    height: 18,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : const Text('Verify and redeem offer'),
          ),
        ),
      ],
    ),
  );

  Future<void> _confirmRedemption() async {
    final amount = int.tryParse(_eligibleAmountController.text.trim());
    final products = _eligibleProductsController.text
        .split(',')
        .map((item) => item.trim())
        .where((item) => item.isNotEmpty)
        .toList(growable: false);
    const branch = 'Hyderabad';
    if (_claimCodeController.text.trim().isEmpty ||
        amount == null ||
        amount < 0 ||
        products.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'Enter a claim code, valid amount and eligible products.',
          ),
        ),
      );
      return;
    }

    setState(() => _confirmingRedemption = true);
    try {
      final result = await FirebaseFunctions.instance
          .httpsCallable('confirmDiscountRedemption')
          .call({
            'code': _claimCodeController.text.trim(),
            'eligiblePurchaseAmountInr': amount,
            'productNames': products,
            'branch': branch,
          });
      final data = Map<String, dynamic>.from(result.data as Map);
      if (!mounted) return;
      _claimCodeController.clear();
      _eligibleAmountController.clear();
      _eligibleProductsController.clear();
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            'Offer verified. Customer saves ₹${data['discountAmountInr']}.',
          ),
        ),
      );
      await _loadRedemptions();
    } on FirebaseFunctionsException catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(error.message ?? 'Offer could not be redeemed.'),
          ),
        );
      }
    } on Object catch (error, stackTrace) {
      FlutterError.reportError(
        FlutterErrorDetails(
          exception: error,
          stack: stackTrace,
          library: 'Subberry business discount redemption',
        ),
      );
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Offer could not be redeemed. Please try again.'),
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _confirmingRedemption = false);
    }
  }

  Widget _redemptionHistory() => Container(
    padding: const EdgeInsets.all(15),
    decoration: BoxDecoration(
      color: SubberryColors.paper,
      borderRadius: BorderRadius.circular(18),
      border: Border.all(color: SubberryColors.line),
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          'Recent redemptions',
          style: Theme.of(context).textTheme.titleMedium,
        ),
        const SizedBox(height: 10),
        if (_loadingRedemptions)
          const Center(child: CircularProgressIndicator())
        else if (_redemptionHistoryError != null)
          Text(
            _redemptionHistoryError!,
            style: TextStyle(color: Theme.of(context).colorScheme.error),
          )
        else if (_redemptions.isEmpty)
          const Text(
            'No redeemed offers yet.',
            style: TextStyle(color: SubberryColors.muted, fontSize: 10),
          )
        else
          for (final redemption in _redemptions)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 6),
              child: Row(
                children: [
                  const Icon(
                    Icons.local_offer_outlined,
                    size: 16,
                    color: SubberryColors.action,
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Customer • ${redemption.id.length > 4 ? redemption.id.substring(redemption.id.length - 4) : redemption.id}',
                          style: const TextStyle(
                            fontSize: 11,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        Text(
                          redemption.data['discountName']?.toString() ??
                              'Discount',
                          style: const TextStyle(
                            color: SubberryColors.muted,
                            fontSize: 9,
                          ),
                        ),
                      ],
                    ),
                  ),
                  Text(
                    _redemptionDate(redemption.data['redeemedAt']),
                    style: const TextStyle(
                      color: SubberryColors.muted,
                      fontSize: 9,
                    ),
                  ),
                ],
              ),
            ),
        if (_redemptionHistoryError != null)
          TextButton.icon(
            onPressed: _loadRedemptions,
            icon: const Icon(Icons.refresh_rounded),
            label: const Text('Retry'),
          ),
      ],
    ),
  );

  String _redemptionDate(Object? value) {
    final date = value is Timestamp
        ? value.toDate()
        : value is DateTime
        ? value
        : null;
    if (date == null) return 'Recently';
    return '${date.day.toString().padLeft(2, '0')}/${date.month.toString().padLeft(2, '0')}/${date.year}';
  }

  Future<void> _editDiscount([BusinessDiscount? discount]) async {
    if (!widget.canManage) return;
    final result = await showModalBottomSheet<BusinessDiscount>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      backgroundColor: SubberryColors.canvas,
      builder: (_) => _DiscountForm(discount: discount),
    );
    final businessId = widget.businessId;
    if (result == null || businessId == null || !mounted) return;
    final id = discount?.id.isNotEmpty == true
        ? discount!.id
        : FirebaseFirestore.instance
              .collection('businesses')
              .doc(businessId)
              .collection('discounts')
              .doc()
              .id;
    try {
      await FirestoreRepository.instance.saveBusinessDiscount(
        businessId: businessId,
        discountId: id,
        discount: result.copyWith(id: id, branches: const ['Hyderabad']),
      );
    } on Object catch (error, stackTrace) {
      FlutterError.reportError(
        FlutterErrorDetails(
          exception: error,
          stack: stackTrace,
          library: 'Subberry business discount management',
        ),
      );
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text(
              'Discount could not be saved. Check your business access and try again.',
            ),
          ),
        );
      }
    }
  }

  Future<void> _toggleDiscount(BusinessDiscount discount) async {
    if (!widget.canManage) return;
    final nextStatus = discount.status == DiscountStatus.active
        ? DiscountStatus.inactive
        : DiscountStatus.active;
    final businessId = widget.businessId;
    if (businessId == null || discount.id.isEmpty) return;
    try {
      await FirestoreRepository.instance.saveBusinessDiscount(
        businessId: businessId,
        discountId: discount.id,
        discount: discount.copyWith(status: nextStatus),
      );
    } on Object catch (error, stackTrace) {
      FlutterError.reportError(
        FlutterErrorDetails(
          exception: error,
          stack: stackTrace,
          library: 'Subberry business discount management',
        ),
      );
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text(
              'Discount status could not be updated. Check your business access and try again.',
            ),
          ),
        );
      }
    }
  }
}

class _LoyaltyProgressCard extends StatelessWidget {
  const _LoyaltyProgressCard({required this.member});
  final LoyaltyMember member;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.all(13),
    decoration: BoxDecoration(
      color: SubberryColors.paper,
      borderRadius: BorderRadius.circular(16),
      border: Border.all(color: SubberryColors.line),
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Expanded(
              child: Text(
                member.name,
                style: const TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
            BusinessStatusBadge(label: member.currentTier),
          ],
        ),
        const SizedBox(height: 5),
        Text(
          'Highest tier: ${member.highestTier} · '
          '${formatBusinessCurrency(member.spend)} spend',
          style: const TextStyle(color: SubberryColors.muted, fontSize: 10),
        ),
        const SizedBox(height: 9),
        ClipRRect(
          borderRadius: BorderRadius.circular(10),
          child: LinearProgressIndicator(
            value: member.progress,
            minHeight: 6,
            backgroundColor: SubberryColors.selection,
            color: SubberryColors.action,
          ),
        ),
        const SizedBox(height: 5),
        Text(
          member.nextTierSpend <= 0
              ? 'Tier progression threshold is not configured'
              : member.progress >= 1
              ? 'Highest tier reached'
              : '${formatBusinessCurrency(member.nextTierSpend - member.spend)} to next tier',
          style: const TextStyle(color: SubberryColors.muted, fontSize: 9),
        ),
      ],
    ),
  );
}

class _DiscountCard extends StatelessWidget {
  const _DiscountCard({
    required this.discount,
    required this.onEdit,
    required this.onToggle,
    required this.canManage,
  });

  final BusinessDiscount discount;
  final VoidCallback onEdit;
  final VoidCallback onToggle;
  final bool canManage;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.all(14),
    decoration: BoxDecoration(
      color: SubberryColors.paper,
      borderRadius: BorderRadius.circular(18),
      border: Border.all(color: SubberryColors.line),
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Expanded(
              child: Text(
                discount.name,
                style: Theme.of(context).textTheme.titleMedium,
              ),
            ),
            BusinessStatusBadge(label: discount.status.label),
          ],
        ),
        const SizedBox(height: 4),
        Text(
          discount.description,
          style: const TextStyle(color: SubberryColors.muted, fontSize: 10),
        ),
        const SizedBox(height: 11),
        Wrap(
          spacing: 6,
          runSpacing: 6,
          children: [
            _DiscountInfoPill(
              discount.isPercentage
                  ? '${discount.value.toStringAsFixed(0)}% off'
                  : '${formatBusinessCurrency(discount.value)} off',
            ),
            _DiscountInfoPill('Limit: ${discount.usageLimit}'),
            _DiscountInfoPill(
              'Min. ${formatBusinessCurrency(discount.minimumPurchase)}',
            ),
          ],
        ),
        const SizedBox(height: 10),
        Text(
          '${discount.tiers.join(', ')} · ${discount.products.join(', ')}',
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
          style: const TextStyle(color: SubberryColors.ink, fontSize: 10),
        ),
        const SizedBox(height: 4),
        Text(
          '${formatBusinessDate(discount.startsOn)} — ${formatBusinessDate(discount.endsOn)}'
          ' · ${discount.branches.join(', ')}',
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
          style: const TextStyle(color: SubberryColors.muted, fontSize: 9),
        ),
        const SizedBox(height: 9),
        if (canManage)
          Row(
            children: [
              TextButton.icon(
                onPressed: onEdit,
                icon: const Icon(Icons.edit_outlined, size: 15),
                label: const Text('Edit'),
              ),
              const Spacer(),
              TextButton(
                onPressed: onToggle,
                child: Text(
                  discount.status == DiscountStatus.active
                      ? 'Deactivate'
                      : 'Activate',
                ),
              ),
            ],
          ),
      ],
    ),
  );
}

class _DiscountInfoPill extends StatelessWidget {
  const _DiscountInfoPill(this.label);
  final String label;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 5),
    decoration: BoxDecoration(
      color: SubberryColors.selection,
      borderRadius: BorderRadius.circular(20),
    ),
    child: Text(
      label,
      style: const TextStyle(
        color: SubberryColors.action,
        fontSize: 9,
        fontWeight: FontWeight.w700,
      ),
    ),
  );
}

class _DiscountForm extends StatefulWidget {
  const _DiscountForm({this.discount});
  final BusinessDiscount? discount;

  @override
  State<_DiscountForm> createState() => _DiscountFormState();
}

class _DiscountFormState extends State<_DiscountForm> {
  final _formKey = GlobalKey<FormState>();
  late final _name = TextEditingController(text: widget.discount?.name ?? '');
  late final _description = TextEditingController(
    text: widget.discount?.description ?? '',
  );
  late final _value = TextEditingController(
    text: widget.discount?.value.toStringAsFixed(0) ?? '',
  );
  late final _tiers = TextEditingController(
    text: widget.discount?.tiers.join(', ') ?? '',
  );
  late final _products = TextEditingController(
    text: widget.discount?.products.join(', ') ?? '',
  );
  late final _branches = TextEditingController(text: 'Hyderabad');
  late final _usageLimit = TextEditingController(
    text: widget.discount?.usageLimit.toString() ?? '',
  );
  late final _minimumPurchase = TextEditingController(
    text: widget.discount?.minimumPurchase.toString() ?? '',
  );
  late bool _isPercentage = widget.discount?.isPercentage ?? true;
  late DiscountStatus _status =
      widget.discount?.status ?? DiscountStatus.active;
  late DateTime _startsOn = widget.discount?.startsOn ?? DateTime.now();
  late DateTime _endsOn =
      widget.discount?.endsOn ?? DateTime.now().add(const Duration(days: 30));

  @override
  void dispose() {
    _name.dispose();
    _description.dispose();
    _value.dispose();
    _tiers.dispose();
    _products.dispose();
    _branches.dispose();
    _usageLimit.dispose();
    _minimumPurchase.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => _FormScaffold(
    title: widget.discount == null ? 'Add discount' : 'Edit discount',
    formKey: _formKey,
    onSave: _save,
    saveLabel: 'Save discount',
    fields: [
      TextFormField(
        controller: _name,
        decoration: businessInputDecoration('Discount name'),
        validator: _required,
      ),
      const SizedBox(height: 10),
      TextFormField(
        controller: _description,
        decoration: businessInputDecoration('Description'),
        minLines: 2,
        maxLines: 3,
        validator: _required,
      ),
      const SizedBox(height: 10),
      DropdownButtonFormField<bool>(
        initialValue: _isPercentage,
        decoration: businessInputDecoration('Discount type'),
        items: const [
          DropdownMenuItem(value: true, child: Text('Percentage discount')),
          DropdownMenuItem(value: false, child: Text('Fixed amount')),
        ],
        onChanged: (value) => setState(() => _isPercentage = value ?? true),
      ),
      const SizedBox(height: 10),
      TextFormField(
        controller: _value,
        keyboardType: const TextInputType.numberWithOptions(decimal: true),
        decoration: businessInputDecoration(
          _isPercentage ? 'Percentage (0–100)' : 'Amount (₹)',
        ),
        validator: (value) {
          final parsed = double.tryParse(value ?? '');
          return parsed == null ||
                  parsed <= 0 ||
                  (_isPercentage && parsed > 100)
              ? 'Enter a valid discount value.'
              : null;
        },
      ),
      const SizedBox(height: 10),
      TextFormField(
        controller: _tiers,
        decoration: businessInputDecoration(
          'Applicable membership tiers',
          hint: 'Separate values with commas',
        ),
        validator: _required,
      ),
      const SizedBox(height: 10),
      TextFormField(
        controller: _products,
        decoration: businessInputDecoration(
          'Eligible products or services',
          hint: 'Separate values with commas',
        ),
        validator: _required,
      ),
      const SizedBox(height: 10),
      TextFormField(
        controller: _branches,
        readOnly: true,
        decoration: businessInputDecoration(
          'Applicable branches',
          hint: 'Separate values with commas',
        ),
        validator: _required,
      ),
      const SizedBox(height: 10),
      Row(
        children: [
          Expanded(
            child: _DatePickerField(
              label: 'Starts on',
              date: _startsOn,
              onSelected: (date) => setState(() => _startsOn = date),
            ),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: _DatePickerField(
              label: 'Ends on',
              date: _endsOn,
              onSelected: (date) => setState(() => _endsOn = date),
            ),
          ),
        ],
      ),
      const SizedBox(height: 10),
      TextFormField(
        controller: _usageLimit,
        keyboardType: TextInputType.number,
        decoration: businessInputDecoration('Usage limit / redemption cap'),
        validator: _positiveInteger,
      ),
      const SizedBox(height: 10),
      TextFormField(
        controller: _minimumPurchase,
        keyboardType: TextInputType.number,
        decoration: businessInputDecoration('Minimum purchase (₹)'),
        validator: _nonNegativeInteger,
      ),
      const SizedBox(height: 10),
      DropdownButtonFormField<DiscountStatus>(
        initialValue: _status,
        decoration: businessInputDecoration('Discount status'),
        items: [
          for (final status in DiscountStatus.values)
            DropdownMenuItem(value: status, child: Text(status.label)),
        ],
        onChanged: (value) =>
            setState(() => _status = value ?? DiscountStatus.active),
      ),
    ],
  );

  List<String> _splitValues(String value) => value
      .split(',')
      .map((item) => item.trim())
      .where((item) => item.isNotEmpty)
      .toList();

  String? _required(String? value) =>
      value == null || value.trim().isEmpty ? 'This field is required.' : null;

  String? _positiveInteger(String? value) {
    final parsed = int.tryParse(value ?? '');
    return parsed == null || parsed <= 0 ? 'Enter a positive number.' : null;
  }

  String? _nonNegativeInteger(String? value) {
    final parsed = int.tryParse(value ?? '');
    return parsed == null || parsed < 0 ? 'Enter a non-negative number.' : null;
  }

  void _save() {
    if (!_formKey.currentState!.validate()) return;
    if (_endsOn.isBefore(_startsOn)) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('End date must be on or after start date.'),
        ),
      );
      return;
    }
    Navigator.pop(
      context,
      BusinessDiscount(
        name: _name.text.trim(),
        description: _description.text.trim(),
        isPercentage: _isPercentage,
        value: double.parse(_value.text.trim()),
        tiers: _splitValues(_tiers.text),
        products: _splitValues(_products.text),
        branches: _splitValues(_branches.text),
        startsOn: _startsOn,
        endsOn: _endsOn,
        usageLimit: int.parse(_usageLimit.text.trim()),
        redemptions: widget.discount?.redemptions ?? 0,
        minimumPurchase: int.parse(_minimumPurchase.text.trim()),
        status: _status,
      ),
    );
  }
}

class _DatePickerField extends StatelessWidget {
  const _DatePickerField({
    required this.label,
    required this.date,
    required this.onSelected,
  });

  final String label;
  final DateTime date;
  final ValueChanged<DateTime> onSelected;

  @override
  Widget build(BuildContext context) => InkWell(
    borderRadius: BorderRadius.circular(16),
    onTap: () async {
      final selected = await showDatePicker(
        context: context,
        initialDate: date,
        firstDate: DateTime(2020),
        lastDate: DateTime(2100),
      );
      if (selected != null) onSelected(selected);
    },
    child: InputDecorator(
      decoration: businessInputDecoration(label),
      child: Text(
        formatBusinessDate(date),
        style: const TextStyle(color: SubberryColors.ink, fontSize: 11),
      ),
    ),
  );
}

class _FormScaffold extends StatelessWidget {
  const _FormScaffold({
    required this.title,
    required this.formKey,
    required this.onSave,
    required this.saveLabel,
    required this.fields,
  });

  final String title;
  final GlobalKey<FormState> formKey;
  final VoidCallback onSave;
  final String saveLabel;
  final List<Widget> fields;

  @override
  Widget build(BuildContext context) => SafeArea(
    child: Padding(
      padding: EdgeInsets.fromLTRB(
        20,
        0,
        20,
        MediaQuery.viewInsetsOf(context).bottom + 18,
      ),
      child: Form(
        key: formKey,
        child: SingleChildScrollView(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(title, style: Theme.of(context).textTheme.titleLarge),
              const SizedBox(height: 15),
              ...fields,
              const SizedBox(height: 15),
              SizedBox(
                width: double.infinity,
                child: FilledButton(onPressed: onSave, child: Text(saveLabel)),
              ),
            ],
          ),
        ),
      ),
    ),
  );
}
