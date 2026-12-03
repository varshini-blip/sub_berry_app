import 'dart:async';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../design/subberry_theme.dart';
import '../models/business_management.dart';
import '../services/firestore_repository.dart';
import 'business_module_components.dart';

class BusinessTransactionsScreen extends StatefulWidget {
  const BusinessTransactionsScreen({
    super.key,
    required this.onSwitchToCustomer,
    required this.businessId,
  });

  final VoidCallback onSwitchToCustomer;
  final String? businessId;

  @override
  State<BusinessTransactionsScreen> createState() =>
      _BusinessTransactionsScreenState();
}

class _BusinessTransactionsScreenState
    extends State<BusinessTransactionsScreen> {
  final _searchController = TextEditingController();
  StreamSubscription<List<FirestoreDocument>>? _listener;
  List<BusinessTransaction> _transactions = const [];
  bool _loading = true;
  String? _loadError;
  String _statusFilter = 'All';
  String _businessFilter = 'All';
  String _dateFilter = 'All dates';

  @override
  void initState() {
    super.initState();
    _watchTransactions();
  }

  @override
  void didUpdateWidget(covariant BusinessTransactionsScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.businessId != widget.businessId) _watchTransactions();
  }

  @override
  void dispose() {
    unawaited(_listener?.cancel());
    _searchController.dispose();
    super.dispose();
  }

  void _watchTransactions() {
    unawaited(_listener?.cancel());
    final id = widget.businessId;
    setState(() {
      _transactions = const [];
      _loading = true;
      _loadError = null;
    });
    if (id == null || id.trim().isEmpty) {
      setState(() {
        _loading = false;
        _loadError = 'This account has no business workspace assigned.';
      });
      return;
    }
    _listener = FirestoreRepository.instance
        .watchBusinessTransactions(id)
        .timeout(const Duration(seconds: 15))
        .listen(
          (records) {
            if (!mounted) return;
            setState(() {
              _transactions = records
                  .map(
                    (record) => BusinessTransaction.fromFirestore(
                      id: record.id,
                      data: record.data,
                    ),
                  )
                  .toList(growable: false);
              _loading = false;
              _loadError = null;
            });
          },
          onError: (Object error) {
            if (!mounted) return;
            setState(() {
              _loading = false;
              _loadError = 'Transaction records could not be loaded.';
            });
          },
        );
  }

  List<BusinessTransaction> get _filteredTransactions {
    final query = _searchController.text.trim().toLowerCase();
    final now = DateTime.now();
    return _transactions.where((transaction) {
      final matchesQuery =
          query.isEmpty ||
          transaction.id.toLowerCase().contains(query) ||
          transaction.customer.toLowerCase().contains(query) ||
          transaction.business.toLowerCase().contains(query);
      final matchesStatus =
          _statusFilter == 'All' || transaction.status.label == _statusFilter;
      final matchesBusiness =
          _businessFilter == 'All' || transaction.business == _businessFilter;
      final matchesDate = switch (_dateFilter) {
        'Today' => _sameDay(transaction.date, now),
        'Last 7 days' => !transaction.date.isBefore(
          DateTime(
            now.year,
            now.month,
            now.day,
          ).subtract(const Duration(days: 6)),
        ),
        'Last 30 days' => !transaction.date.isBefore(
          DateTime(
            now.year,
            now.month,
            now.day,
          ).subtract(const Duration(days: 29)),
        ),
        _ => true,
      };
      return matchesQuery && matchesStatus && matchesBusiness && matchesDate;
    }).toList();
  }

  bool _sameDay(DateTime first, DateTime second) =>
      first.year == second.year &&
      first.month == second.month &&
      first.day == second.day;

  @override
  Widget build(BuildContext context) {
    if (_loading) {
      return const Center(child: CircularProgressIndicator());
    }
    if (_loadError != null) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              BusinessEmptyState(
                title: 'Transactions unavailable',
                message: _loadError!,
              ),
              TextButton.icon(
                onPressed: _watchTransactions,
                icon: const Icon(Icons.refresh_rounded),
                label: const Text('Retry'),
              ),
            ],
          ),
        ),
      );
    }
    final filtered = _filteredTransactions;
    final businesses = _transactions.map((item) => item.business).toSet();
    return SingleChildScrollView(
      physics: const BouncingScrollPhysics(),
      padding: const EdgeInsets.fromLTRB(20, 10, 20, 30),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          BusinessPageHeader(
            title: 'Transactions',
            subtitle: 'Review payments, discounts and customer receipts',
            onSwitchToCustomer: widget.onSwitchToCustomer,
            actions: [
              IconButton(
                tooltip: 'Export CSV',
                onPressed: _exportCsv,
                icon: const Icon(Icons.file_download_outlined),
                color: SubberryColors.berry,
              ),
            ],
          ),
          const SizedBox(height: 18),
          BusinessMetricGrid(
            metrics: [
              BusinessMetric(
                'Total transactions',
                '${_transactions.length}',
                Icons.receipt_long_rounded,
              ),
              for (final status in TransactionStatus.values)
                BusinessMetric(
                  status.label,
                  '${_transactions.where((transaction) => transaction.status == status).length}',
                  Icons.payments_outlined,
                ),
            ],
          ),
          const SizedBox(height: 22),
          BusinessSectionHeading(
            title: 'Payment activity',
            subtitle: '${filtered.length} business transaction records',
          ),
          const SizedBox(height: 11),
          TextField(
            controller: _searchController,
            onChanged: (_) => setState(() {}),
            decoration: businessInputDecoration(
              'Search transactions',
              hint: 'Transaction ID, customer or business',
              prefixIcon: const Icon(Icons.search_rounded),
            ),
          ),
          const SizedBox(height: 9),
          Row(
            children: [
              Expanded(
                child: _filterDropdown(
                  label: 'Payment status',
                  value: _statusFilter,
                  values: [
                    'All',
                    for (final status in TransactionStatus.values) status.label,
                  ],
                  onChanged: (value) =>
                      setState(() => _statusFilter = value ?? 'All'),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: _filterDropdown(
                  label: 'Business',
                  value: _businessFilter,
                  values: ['All', ...businesses],
                  onChanged: (value) =>
                      setState(() => _businessFilter = value ?? 'All'),
                ),
              ),
            ],
          ),
          const SizedBox(height: 9),
          _filterDropdown(
            label: 'Date range',
            value: _dateFilter,
            values: const ['All dates', 'Today', 'Last 7 days', 'Last 30 days'],
            onChanged: (value) =>
                setState(() => _dateFilter = value ?? 'All dates'),
          ),
          const SizedBox(height: 13),
          if (filtered.isEmpty)
            const BusinessEmptyState(
              title: 'No transactions found',
              message:
                  'No real transaction records match the selected filters.',
            )
          else
            for (final transaction in filtered)
              Padding(
                padding: const EdgeInsets.only(bottom: 10),
                child: _TransactionCard(
                  transaction: transaction,
                  onTap: () => _showTransactionDetails(transaction),
                ),
              ),
        ],
      ),
    );
  }

  Widget _filterDropdown({
    required String label,
    required String value,
    required List<String> values,
    required ValueChanged<String?> onChanged,
  }) => DropdownButtonFormField<String>(
    initialValue: value,
    isExpanded: true,
    decoration: businessInputDecoration(label),
    items: [
      for (final item in values)
        DropdownMenuItem(
          value: item,
          child: Text(item, overflow: TextOverflow.ellipsis),
        ),
    ],
    onChanged: onChanged,
  );

  Future<void> _exportCsv() async {
    const header =
        'Transaction ID,Customer,Business,Bill amount,Discount,Final amount,'
        'Payment method,Date,Status';
    final rows = _filteredTransactions.map(
      (item) =>
          '${item.id},${item.customer},${item.business},${item.billAmount},'
          '${item.discount},${item.amount},${item.paymentMethod},'
          '${_transactionDate(item.date)},${item.status.label}',
    );
    await Clipboard.setData(ClipboardData(text: [header, ...rows].join('\n')));
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('Business transaction CSV copied.')),
    );
  }

  Future<void> _showTransactionDetails(BusinessTransaction transaction) async {
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      backgroundColor: SubberryColors.canvas,
      builder: (sheetContext) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 4, 20, 20),
          child: SingleChildScrollView(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        'Transaction receipt',
                        style: Theme.of(sheetContext).textTheme.headlineMedium,
                      ),
                    ),
                    BusinessStatusBadge(label: transaction.status.label),
                  ],
                ),
                const SizedBox(height: 5),
                Text(
                  '${transaction.id} · ${_transactionDate(transaction.date)}',
                  style: const TextStyle(
                    color: SubberryColors.muted,
                    fontSize: 11,
                  ),
                ),
                const SizedBox(height: 16),
                _ReceiptRow('Customer', transaction.customer),
                _ReceiptRow('Business', transaction.business),
                _ReceiptRow('Payment method', transaction.paymentMethod),
                _ReceiptRow(
                  'Qualifying spend',
                  transaction.qualifyingSpend == null
                      ? 'Not recorded'
                      : formatBusinessCurrency(transaction.qualifyingSpend!),
                ),
                const Divider(height: 22),
                Text(
                  'Purchase details',
                  style: Theme.of(sheetContext).textTheme.titleMedium,
                ),
                const SizedBox(height: 8),
                for (final item in transaction.purchaseItems)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 6),
                    child: Row(
                      children: [
                        const Icon(
                          Icons.shopping_bag_outlined,
                          size: 15,
                          color: SubberryColors.violet,
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            item,
                            style: const TextStyle(fontSize: 12),
                          ),
                        ),
                      ],
                    ),
                  ),
                const Divider(height: 22),
                _ReceiptRow(
                  'Bill amount',
                  formatBusinessCurrency(transaction.billAmount),
                ),
                _ReceiptRow(
                  'Discount applied',
                  '−${formatBusinessCurrency(transaction.discount)}',
                ),
                _ReceiptRow(
                  'Paid',
                  formatBusinessCurrency(transaction.amount),
                  emphasize: true,
                ),
                if (transaction.refunds.isNotEmpty) ...[
                  const SizedBox(height: 14),
                  Text(
                    'Refund history',
                    style: Theme.of(sheetContext).textTheme.titleMedium,
                  ),
                  const SizedBox(height: 6),
                  for (final refund in transaction.refunds)
                    Container(
                      margin: const EdgeInsets.only(top: 7),
                      padding: const EdgeInsets.all(11),
                      decoration: BoxDecoration(
                        color: SubberryColors.lavender.withValues(alpha: .55),
                        borderRadius: BorderRadius.circular(13),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              Expanded(
                                child: Text(
                                  formatBusinessCurrency(refund.amount),
                                  style: const TextStyle(
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                              ),
                              BusinessStatusBadge(label: refund.status),
                            ],
                          ),
                          const SizedBox(height: 4),
                          Text(
                            '${_transactionDate(refund.date)} · ${refund.reason}',
                            style: const TextStyle(
                              color: SubberryColors.muted,
                              fontSize: 10,
                            ),
                          ),
                        ],
                      ),
                    ),
                ],
                if (transaction.status == TransactionStatus.successful)
                  const Padding(
                    padding: EdgeInsets.only(top: 14),
                    child: Text(
                      'Refunds require an authorized backend workflow and are not enabled in this app.',
                      style: TextStyle(
                        color: SubberryColors.muted,
                        fontSize: 11,
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _TransactionCard extends StatelessWidget {
  const _TransactionCard({required this.transaction, required this.onTap});

  final BusinessTransaction transaction;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Material(
    color: SubberryColors.paper,
    borderRadius: BorderRadius.circular(18),
    child: InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(18),
      child: Container(
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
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
                    transaction.id,
                    style: Theme.of(context).textTheme.titleMedium,
                  ),
                ),
                BusinessStatusBadge(label: transaction.status.label),
              ],
            ),
            const SizedBox(height: 4),
            Text(
              '${transaction.customer} · ${transaction.business}',
              style: const TextStyle(color: SubberryColors.muted, fontSize: 10),
            ),
            const Divider(height: 20),
            Row(
              children: [
                Expanded(
                  child: _TransactionDatum(
                    'Bill amount',
                    formatBusinessCurrency(transaction.billAmount),
                  ),
                ),
                Expanded(
                  child: _TransactionDatum(
                    'Discount',
                    '−${formatBusinessCurrency(transaction.discount)}',
                  ),
                ),
                Expanded(
                  child: _TransactionDatum(
                    'Final amount',
                    formatBusinessCurrency(transaction.amount),
                    emphasized: true,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 11),
            Row(
              children: [
                Icon(
                  _paymentIcon(transaction.paymentMethod),
                  size: 16,
                  color: SubberryColors.violet,
                ),
                const SizedBox(width: 5),
                Text(
                  transaction.paymentMethod,
                  style: const TextStyle(fontSize: 10),
                ),
                const Spacer(),
                Text(
                  _transactionDate(transaction.date),
                  style: const TextStyle(
                    color: SubberryColors.muted,
                    fontSize: 10,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8),
            const Align(
              alignment: Alignment.centerRight,
              child: Text(
                'Receipt & details  ›',
                style: TextStyle(
                  color: SubberryColors.berry,
                  fontSize: 10,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
          ],
        ),
      ),
    ),
  );

  IconData _paymentIcon(String method) => switch (method.toLowerCase()) {
    'upi' => Icons.qr_code_rounded,
    'card' => Icons.credit_card_rounded,
    _ => Icons.payments_outlined,
  };
}

class _TransactionDatum extends StatelessWidget {
  const _TransactionDatum(this.label, this.value, {this.emphasized = false});

  final String label;
  final String value;
  final bool emphasized;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Text(
        label,
        style: const TextStyle(color: SubberryColors.muted, fontSize: 9),
      ),
      const SizedBox(height: 3),
      Text(
        value,
        style: TextStyle(
          color: emphasized ? SubberryColors.berry : SubberryColors.ink,
          fontSize: 11,
          fontWeight: FontWeight.w700,
        ),
      ),
    ],
  );
}

class _ReceiptRow extends StatelessWidget {
  const _ReceiptRow(this.label, this.value, {this.emphasize = false});

  final String label;
  final String value;
  final bool emphasize;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 5),
    child: Row(
      children: [
        Expanded(
          child: Text(
            label,
            style: const TextStyle(color: SubberryColors.muted, fontSize: 12),
          ),
        ),
        Text(
          value,
          style: TextStyle(
            color: SubberryColors.ink,
            fontSize: 12,
            fontWeight: emphasize ? FontWeight.w800 : FontWeight.w600,
          ),
        ),
      ],
    ),
  );
}

String _transactionDate(DateTime date) => date.millisecondsSinceEpoch == 0
    ? 'Not recorded'
    : formatBusinessDate(date);
