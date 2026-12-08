import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../design/subberry_theme.dart';
import '../models/business_management.dart';
import '../services/firestore_repository.dart';
import 'business_module_components.dart';

class BusinessCustomersScreen extends StatefulWidget {
  const BusinessCustomersScreen({
    super.key,
    required this.businessId,
    this.membershipTier,
  });

  final String? businessId;
  final String? membershipTier;

  @override
  State<BusinessCustomersScreen> createState() =>
      _BusinessCustomersScreenState();
}

class _BusinessCustomersScreenState extends State<BusinessCustomersScreen> {
  final _searchController = TextEditingController();
  StreamSubscription<List<FirestoreDocument>>? _listener;
  StreamSubscription<List<FirestoreDocument>>? _loyaltyListener;
  List<FirestoreDocument> _customers = const [];
  List<FirestoreDocument> _loyaltyMembers = const [];
  bool _loading = true;
  String? _error;
  String? _customerError;
  String? _loyaltyError;

  @override
  void initState() {
    super.initState();
    _watchCustomers();
  }

  @override
  void didUpdateWidget(covariant BusinessCustomersScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.businessId != widget.businessId) _watchCustomers();
  }

  @override
  void dispose() {
    unawaited(_listener?.cancel());
    unawaited(_loyaltyListener?.cancel());
    _searchController.dispose();
    super.dispose();
  }

  void _watchCustomers() {
    unawaited(_listener?.cancel());
    unawaited(_loyaltyListener?.cancel());
    final id = widget.businessId;
    if (id == null || id.trim().isEmpty) {
      setState(() {
        _loading = false;
        _error = 'This account has no business workspace assigned.';
      });
      return;
    }
    setState(() {
      _loading = true;
      _error = null;
      _customerError = null;
      _loyaltyError = null;
      _customers = const [];
      _loyaltyMembers = const [];
    });
    final awaitingFirstValue = {'customers', 'loyalty'};
    void received(String source) {
      if (awaitingFirstValue.remove(source) && awaitingFirstValue.isEmpty) {
        setState(() => _loading = false);
      }
    }

    _listener =
        FirestoreRepository.instance.watchBusinessCustomers(id).listen(
          (records) {
            if (!mounted) return;
            setState(() {
              _customers = records;
              _customerError = null;
              _error = _loyaltyError;
            });
            received('customers');
          },
          onError: (Object error) {
            if (!mounted) return;
            received('customers');
            setState(() {
              _loading = false;
              _customerError = 'Business customer records could not be loaded.';
              _error = _customerError;
            });
          },
        );
    _loyaltyListener =
        FirestoreRepository.instance.watchBusinessLoyaltyMembers(id).listen(
          (records) {
            if (!mounted) return;
            setState(() {
              _loyaltyMembers = records;
              _loyaltyError = null;
              _error = _customerError;
            });
            received('loyalty');
          },
          onError: (Object error) {
            if (!mounted) return;
            received('loyalty');
            setState(() {
              _loading = false;
              _loyaltyError = 'Customer loyalty records could not be loaded.';
              _error = _loyaltyError;
            });
          },
        );
  }

  List<FirestoreDocument> _filteredCustomers(
    Map<String, Map<String, dynamic>> loyaltyById,
  ) {
    final query = _searchController.text.trim().toLowerCase();
    final tier = widget.membershipTier;
    final customers = {
      for (final member in _loyaltyMembers) member.id: member,
      for (final customer in _customers) customer.id: customer,
    };
    return customers.values
        .where((record) {
          if (tier != null &&
              !belongsToMembershipTier(loyaltyById[record.id], tier)) {
            return false;
          }
          if (query.isEmpty) return true;
          final values = [
            record.data['displayName'],
            record.data['name'],
            record.data['email'],
            record.data['phone'],
            record.data['phoneNumber'],
            record.id,
          ];
          return values.any(
            (value) =>
                value != null && value.toString().toLowerCase().contains(query),
          );
        })
        .toList(growable: false);
  }

  @override
  Widget build(BuildContext context) {
    final loyaltyById = {
      for (final member in _loyaltyMembers) member.id: member.data,
    };
    final customers = _filteredCustomers(loyaltyById);
    final tier = widget.membershipTier;
    return SingleChildScrollView(
      physics: const BouncingScrollPhysics(),
      padding: const EdgeInsets.fromLTRB(20, 10, 20, 30),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          BusinessPageHeader(
            title: 'Customers',
            subtitle: tier == null
                ? 'Business-scoped customer records and loyalty status'
                : '$tier Membership',
            onSwitchToCustomer: _ignoreBusinessModeSwitch,
          ),
          const SizedBox(height: 17),
          TextField(
            controller: _searchController,
            onChanged: (_) => setState(() {}),
            decoration: businessInputDecoration(
              'Search customers',
              hint: 'Name, phone number or email',
              prefixIcon: const Icon(Icons.search_rounded),
            ),
          ),
          const SizedBox(height: 13),
          if (_loading)
            const Center(child: CircularProgressIndicator())
          else if (_error != null)
            Column(
              children: [
                BusinessEmptyState(
                  title: 'Customer data unavailable',
                  message: _error!,
                ),
                TextButton.icon(
                  onPressed: _watchCustomers,
                  icon: const Icon(Icons.refresh_rounded),
                  label: const Text('Retry'),
                ),
              ],
            )
          else if (customers.isEmpty)
            BusinessEmptyState(
              title: tier != null
                  ? 'No customers match this tier'
                  : _customers.isEmpty && _loyaltyMembers.isEmpty
                  ? 'No business customers yet'
                  : 'No customers match',
              message: tier != null
                  ? 'Customers appear here when their verified purchases qualify for $tier Membership.'
                  : _customers.isEmpty && _loyaltyMembers.isEmpty
                  ? 'Customer summaries will appear here when the trusted backend populates this business workspace.'
                  : 'Try a different name, phone number or email.',
            )
          else
            for (final customer in customers)
              Padding(
                padding: const EdgeInsets.only(bottom: 9),
                child: _CustomerCard(
                  customer: customer,
                  loyalty: loyaltyById[customer.id],
                  onTap: () =>
                      _showCustomerDetails(customer, loyaltyById[customer.id]),
                ),
              ),
        ],
      ),
    );
  }

  Future<void> _showCustomerDetails(
    FirestoreDocument customer,
    Map<String, dynamic>? loyalty,
  ) async {
    final data = customer.data;
    final displayName = (data['displayName'] ?? data['name'] ?? 'Customer')
        .toString();
    final businessId = widget.businessId;
    final spendPaise = loyalty?['spendPaise'] ?? data['spendPaise'];
    final qualifyingSpend =
        loyalty?['qualifyingSpendInr'] ??
        loyalty?['spendInr'] ??
        data['qualifyingSpendInr'];
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      backgroundColor: SubberryColors.canvas,
      builder: (context) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 4, 20, 20),
          child: SingleChildScrollView(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  displayName,
                  style: Theme.of(context).textTheme.headlineMedium,
                ),
                const SizedBox(height: 12),
                _CustomerInfo('Email', _customerValue(data['email'])),
                _CustomerInfo(
                  'Phone',
                  _customerValue(data['phone'] ?? data['phoneNumber']),
                ),
                _CustomerInfo(
                  'Membership status',
                  _customerValue(
                    data['membershipStatus'] ?? data['subscriptionStatus'],
                  ),
                ),
                _CustomerInfo(
                  'Loyalty tier',
                  _customerValue(
                    loyalty?['currentTier'] ??
                        loyalty?['tier'] ??
                        data['currentTier'],
                  ),
                ),
                _CustomerInfo(
                  'Qualifying spend',
                  spendPaise is num
                      ? formatBusinessCurrency(spendPaise / 100)
                      : _customerMoney(qualifyingSpend),
                ),
                const SizedBox(height: 12),
                Text(
                  'Purchase history',
                  style: Theme.of(context).textTheme.titleMedium,
                ),
                const SizedBox(height: 8),
                if (businessId == null)
                  const Text('Business workspace is unavailable.')
                else
                  StreamBuilder<List<FirestoreDocument>>(
                    stream: FirestoreRepository.instance
                        .watchBusinessTransactions(businessId),
                    builder: (context, snapshot) {
                      if (snapshot.hasError) {
                        return const Text(
                          'Purchase history is unavailable.',
                          style: TextStyle(color: SubberryColors.muted),
                        );
                      }
                      if (snapshot.connectionState == ConnectionState.waiting) {
                        return const Center(child: CircularProgressIndicator());
                      }
                      final transactions =
                          (snapshot.data ?? const [])
                              .where(
                                (item) =>
                                    item.data['customerId'] == customer.id,
                              )
                              .map(
                                (item) => BusinessTransaction.fromFirestore(
                                  id: item.id,
                                  data: item.data,
                                ),
                              )
                              .toList()
                            ..sort(
                              (left, right) => right.date.compareTo(left.date),
                            );
                      if (transactions.isEmpty) {
                        return const Text(
                          'No transaction records are available.',
                          style: TextStyle(color: SubberryColors.muted),
                        );
                      }
                      return Column(
                        children: [
                          for (final transaction in transactions)
                            ListTile(
                              contentPadding: EdgeInsets.zero,
                              title: Text(
                                formatBusinessCurrency(transaction.amount),
                              ),
                              subtitle: Text(
                                '${transaction.status.label} · ${formatBusinessDate(transaction.date)}',
                              ),
                            ),
                        ],
                      );
                    },
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _CustomerCard extends StatelessWidget {
  const _CustomerCard({
    required this.customer,
    required this.loyalty,
    required this.onTap,
  });

  final FirestoreDocument customer;
  final Map<String, dynamic>? loyalty;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final name =
        (customer.data['displayName'] ?? customer.data['name'] ?? 'Customer')
            .toString();
    final tier =
        loyalty?['currentTier'] ??
        loyalty?['tier'] ??
        customer.data['currentTier'];
    return Card(
      child: ListTile(
        leading: const CircleAvatar(child: Icon(Icons.person_outline_rounded)),
        title: Text(name),
        subtitle: Text(
          [
            customer.data['email']?.toString(),
            customer.data['phone']?.toString() ??
                customer.data['phoneNumber']?.toString(),
            tier == null ? null : 'Tier: $tier',
          ].whereType<String>().where((value) => value.isNotEmpty).join(' · '),
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
        ),
        trailing: const Icon(Icons.chevron_right_rounded),
        onTap: onTap,
      ),
    );
  }
}

class _CustomerInfo extends StatelessWidget {
  const _CustomerInfo(this.label, this.value);

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) => ListTile(
    contentPadding: EdgeInsets.zero,
    dense: true,
    title: Text(label, style: const TextStyle(color: SubberryColors.muted)),
    subtitle: Text(value),
  );
}

String _customerValue(Object? value) =>
    value == null || value.toString().trim().isEmpty
    ? 'Not recorded'
    : value.toString();

String _customerMoney(Object? value) {
  if (value is! num) return 'Not recorded';
  return formatBusinessCurrency(value);
}

void _ignoreBusinessModeSwitch() {}
