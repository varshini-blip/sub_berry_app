import 'dart:async';
import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../design/subberry_theme.dart';
import '../models/business_management.dart';
import '../services/firestore_repository.dart';
import 'business_module_components.dart';

class BusinessAnalyticsScreen extends StatefulWidget {
  const BusinessAnalyticsScreen({super.key, required this.businessId});

  final String? businessId;

  @override
  State<BusinessAnalyticsScreen> createState() =>
      _BusinessAnalyticsScreenState();
}

class _BusinessAnalyticsScreenState extends State<BusinessAnalyticsScreen> {
  StreamSubscription<List<FirestoreDocument>>? _listener;
  List<BusinessTransaction> _transactions = const [];
  bool _loading = true;
  String? _error;
  String _period = 'Month';

  @override
  void initState() {
    super.initState();
    _watchTransactions();
  }

  @override
  void didUpdateWidget(covariant BusinessAnalyticsScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.businessId != widget.businessId) _watchTransactions();
  }

  @override
  void dispose() {
    unawaited(_listener?.cancel());
    super.dispose();
  }

  void _watchTransactions() {
    unawaited(_listener?.cancel());
    final id = widget.businessId;
    setState(() {
      _transactions = const [];
      _loading = true;
      _error = null;
    });
    if (id == null || id.trim().isEmpty) {
      setState(() {
        _loading = false;
        _error = 'This account has no business workspace assigned.';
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
              _error = null;
            });
          },
          onError: (Object error) {
            if (!mounted) return;
            setState(() {
              _loading = false;
              _error = 'Analytics records could not be loaded.';
            });
          },
        );
  }

  List<BusinessTransaction> get _periodTransactions {
    final now = DateTime.now();
    final start = switch (_period) {
      'Week' => now.subtract(const Duration(days: 7)),
      'Year' => DateTime(now.year, 1, 1),
      _ => DateTime(now.year, now.month, 1),
    };
    return _transactions
        .where(
          (transaction) =>
              !transaction.date.isBefore(start) &&
              transaction.date.isBefore(now.add(const Duration(days: 1))),
        )
        .toList(growable: false);
  }

  @override
  Widget build(BuildContext context) {
    if (_loading) return const Center(child: CircularProgressIndicator());
    if (_error != null) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              BusinessEmptyState(
                title: 'Analytics unavailable',
                message: _error!,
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
    final records = _periodTransactions;
    final successful = records
        .where((item) => item.status == TransactionStatus.successful)
        .toList(growable: false);
    final revenue = successful.fold<int>(0, (sum, item) => sum + item.amount);
    final discount = successful.fold<int>(
      0,
      (sum, item) => sum + item.discount,
    );
    final average = successful.isEmpty
        ? 0
        : (revenue / successful.length).round();
    return SingleChildScrollView(
      physics: const BouncingScrollPhysics(),
      padding: const EdgeInsets.fromLTRB(20, 10, 20, 30),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const BusinessPageHeader(
            title: 'Analytics',
            subtitle: 'Verified business transaction records',
            onSwitchToCustomer: _ignoreAnalyticsModeSwitch,
          ),
          const SizedBox(height: 17),
          SegmentedButton<String>(
            segments: const [
              ButtonSegment(value: 'Week', label: Text('Week')),
              ButtonSegment(value: 'Month', label: Text('Month')),
              ButtonSegment(value: 'Year', label: Text('Year')),
            ],
            selected: {_period},
            onSelectionChanged: (value) =>
                setState(() => _period = value.first),
          ),
          const SizedBox(height: 16),
          BusinessMetricGrid(
            metrics: [
              BusinessMetric(
                'Revenue',
                formatBusinessCurrency(revenue),
                Icons.account_balance_wallet_outlined,
              ),
              BusinessMetric(
                'Successful transactions',
                '${successful.length}',
                Icons.receipt_long_rounded,
              ),
              BusinessMetric(
                'Average bill',
                formatBusinessCurrency(average),
                Icons.shopping_bag_outlined,
              ),
              BusinessMetric(
                'Discounts given',
                formatBusinessCurrency(discount),
                Icons.local_offer_outlined,
              ),
              BusinessMetric(
                'Transaction records',
                '${records.length}',
                Icons.query_stats_rounded,
              ),
            ],
          ),
          const SizedBox(height: 20),
          const BusinessSectionHeading(
            title: 'Revenue activity',
            subtitle: 'Successful transactions within the selected period',
          ),
          const SizedBox(height: 10),
          if (successful.isEmpty)
            const BusinessEmptyState(
              title: 'No revenue data yet',
              message: 'Verified successful transactions will appear here.',
            )
          else
            _RevenueBars(transactions: successful, period: _period),
          const SizedBox(height: 18),
          const BusinessEmptyState(
            title: 'Membership and retention analytics unavailable',
            message: 'Subscription history does not currently include verified revenue and retention aggregates. These metrics require backend aggregation.',
          ),
        ],
      ),
    );
  }
}

class _RevenueBars extends StatelessWidget {
  const _RevenueBars({required this.transactions, required this.period});

  final List<BusinessTransaction> transactions;
  final String period;

  @override
  Widget build(BuildContext context) {
    final now = DateTime.now();
    final barCount = switch (period) {
      'Year' => 12,
      'Month' => DateTime(now.year, now.month + 1, 0).day,
      _ => 7,
    };
    final bars = List<int>.filled(barCount, 0);
    for (final transaction in transactions) {
      final index = period == 'Year'
          ? transaction.date.month - 1
          : period == 'Week'
          ? 6 - now.difference(transaction.date).inDays.clamp(0, 6)
          : transaction.date.day - 1;
      if (index >= 0 && index < bars.length) bars[index] += transaction.amount;
    }
    final maximum = bars.fold<int>(0, math.max);
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: SubberryColors.paper,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: SubberryColors.line),
      ),
      height: 190,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          for (var index = 0; index < bars.length; index++)
            Expanded(
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 2),
                child: Tooltip(
                  message: formatBusinessCurrency(bars[index]),
                  child: Container(
                    height: maximum == 0
                        ? 4
                        : math.max(4, 130 * bars[index] / maximum),
                    decoration: BoxDecoration(
                      color: SubberryColors.berry,
                      borderRadius: BorderRadius.circular(4),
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

void _ignoreAnalyticsModeSwitch() {}
