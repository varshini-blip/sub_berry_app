import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../design/subberry_theme.dart';
import '../models/business_management.dart';
import '../services/firestore_repository.dart';
import 'business_module_components.dart';

class BusinessSubscriptionsScreen extends StatefulWidget {
  const BusinessSubscriptionsScreen({
    super.key,
    required this.onSwitchToCustomer,
    required this.businessId,
    required this.canManage,
    this.plansOnly = false,
  });

  final VoidCallback onSwitchToCustomer;
  final String? businessId;
  final bool canManage;
  final bool plansOnly;

  @override
  State<BusinessSubscriptionsScreen> createState() =>
      _BusinessSubscriptionsScreenState();
}

class _BusinessSubscriptionsScreenState
    extends State<BusinessSubscriptionsScreen> {
  final _searchController = TextEditingController();
  StreamSubscription<List<FirestoreDocument>>? _subscriptionsListener;
  StreamSubscription<List<FirestoreDocument>>? _plansListener;
  List<BusinessSubscription> _subscriptions = const [];
  List<BusinessMembershipPlan> _plans = const [];
  bool _loading = true;
  String? _loadError;
  String? _subscriptionsError;
  String? _plansError;
  String _statusFilter = 'All';
  String _planFilter = 'All';

  @override
  void initState() {
    super.initState();
    _loadBusinessData();
  }

  @override
  void didUpdateWidget(covariant BusinessSubscriptionsScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.businessId != widget.businessId) _loadBusinessData();
  }

  @override
  void dispose() {
    unawaited(_subscriptionsListener?.cancel());
    unawaited(_plansListener?.cancel());
    _searchController.dispose();
    super.dispose();
  }

  void _loadBusinessData() {
    unawaited(_subscriptionsListener?.cancel());
    unawaited(_plansListener?.cancel());
    final businessId = widget.businessId;
    setState(() {
      _subscriptions = const [];
      _plans = const [];
      _loading = true;
      _loadError = null;
      _subscriptionsError = null;
      _plansError = null;
    });
    if (businessId == null || businessId.isEmpty) {
      setState(() {
        _loading = false;
        _loadError = 'This account has no business workspace assigned.';
      });
      return;
    }

    var pendingStreams = 2;
    void receivedFirstValue() {
      pendingStreams--;
      if (pendingStreams == 0 && mounted) {
        setState(() => _loading = false);
      }
    }

    _subscriptionsListener = FirestoreRepository.instance
        .watchBusinessSubscriptions(businessId)
        .timeout(const Duration(seconds: 15))
        .listen(
          (records) {
            if (!mounted) return;
            setState(() {
              _subscriptions = records
                  .map(
                    (record) => BusinessSubscription.fromFirestore(
                      id: record.id,
                      data: record.data,
                    ),
                  )
                  .toList(growable: false);
              _subscriptionsError = null;
              _loadError = _plansError;
            });
            if (pendingStreams > 0) receivedFirstValue();
          },
          onError: (Object error) {
            if (!mounted) return;
            setState(() {
              _loading = false;
              _subscriptionsError = 'Membership records could not be loaded.';
              _loadError = _subscriptionsError;
            });
          },
        );
    _plansListener = FirestoreRepository.instance
        .watchBusinessPlans(businessId)
        .timeout(const Duration(seconds: 15))
        .listen(
          (records) {
            if (!mounted) return;
            setState(() {
              _plans = records
                  .map(
                    (record) => BusinessMembershipPlan.fromFirestore(
                      id: record.id,
                      data: record.data,
                    ),
                  )
                  .toList(growable: false);
              _plansError = null;
              _loadError = _subscriptionsError;
            });
            if (pendingStreams > 0) receivedFirstValue();
          },
          onError: (Object error) {
            if (!mounted) return;
            setState(() {
              _loading = false;
              _plansError = 'Membership plans could not be loaded.';
              _loadError = _plansError;
            });
          },
        );
  }

  List<BusinessSubscription> get _filteredSubscriptions {
    final query = _searchController.text.trim().toLowerCase();
    return _subscriptions.where((subscription) {
      final matchesQuery =
          query.isEmpty ||
          subscription.id.toLowerCase().contains(query) ||
          subscription.customer.toLowerCase().contains(query) ||
          subscription.business.toLowerCase().contains(query);
      final matchesStatus =
          _statusFilter == 'All' || subscription.status.label == _statusFilter;
      final matchesPlan =
          _planFilter == 'All' || subscription.plan == _planFilter;
      return matchesQuery && matchesStatus && matchesPlan;
    }).toList();
  }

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
                title: 'Business memberships unavailable',
                message: _loadError!,
              ),
              TextButton.icon(
                onPressed: _loadBusinessData,
                icon: const Icon(Icons.refresh_rounded),
                label: const Text('Retry'),
              ),
            ],
          ),
        ),
      );
    }
    if (widget.plansOnly) return _buildPlansPage(context);

    final filtered = _filteredSubscriptions;
    return SingleChildScrollView(
      physics: const BouncingScrollPhysics(),
      padding: const EdgeInsets.fromLTRB(20, 10, 20, 30),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          BusinessPageHeader(
            title: 'Subscriptions',
            subtitle: 'Business memberships from verified records',
            onSwitchToCustomer: widget.onSwitchToCustomer,
            actions: widget.canManage
                ? [
                    IconButton(
                      tooltip: 'Manage plans',
                      onPressed: _managePlans,
                      icon: const Icon(Icons.tune_rounded),
                      color: SubberryColors.berry,
                    ),
                  ]
                : const [],
          ),
          const SizedBox(height: 18),
          BusinessMetricGrid(
            metrics: [
              BusinessMetric(
                'Total memberships',
                '${_subscriptions.length}',
                Icons.card_membership_rounded,
              ),
              BusinessMetric(
                'Active memberships',
                '${_subscriptions.where((item) => item.status == SubscriptionStatus.active).length}',
                Icons.card_membership_rounded,
              ),
              BusinessMetric(
                'Cancelled',
                '${_subscriptions.where((item) => item.status == SubscriptionStatus.cancelled).length}',
                Icons.event_busy_rounded,
              ),
              BusinessMetric(
                'Expired',
                '${_subscriptions.where((item) => item.status == SubscriptionStatus.expired).length}',
                Icons.schedule_rounded,
              ),
            ],
          ),
          const SizedBox(height: 22),
          BusinessSectionHeading(
            title: 'Memberships',
            subtitle: '${filtered.length} business membership records',
            action: widget.canManage ? 'Plans' : null,
            onAction: widget.canManage ? _managePlans : null,
          ),
          const SizedBox(height: 11),
          TextField(
            controller: _searchController,
            onChanged: (_) => setState(() {}),
            decoration: businessInputDecoration(
              'Search customer or business',
              hint: 'Name, business or subscription ID',
              prefixIcon: const Icon(Icons.search_rounded),
            ),
          ),
          const SizedBox(height: 9),
          Row(
            children: [
              Expanded(
                child: _filterDropdown(
                  label: 'Status',
                  value: _statusFilter,
                  values: [
                    'All',
                    for (final status in SubscriptionStatus.values)
                      status.label,
                  ],
                  onChanged: (value) =>
                      setState(() => _statusFilter = value ?? 'All'),
                ),
              ),
              const SizedBox(width: 9),
              Expanded(
                child: _filterDropdown(
                  label: 'Plan',
                  value: _planFilter,
                  values: ['All', ..._plans.map((plan) => plan.name)],
                  onChanged: (value) =>
                      setState(() => _planFilter = value ?? 'All'),
                ),
              ),
            ],
          ),
          const SizedBox(height: 13),
          if (filtered.isEmpty)
            const BusinessEmptyState(
              title: 'No subscriptions found',
              message: 'No records match these filters. Business customer memberships appear here after backend verification.',
            )
          else
            for (final subscription in filtered)
              Padding(
                padding: const EdgeInsets.only(bottom: 10),
                child: _SubscriptionCard(
                  subscription: subscription,
                  onTap: () => _showSubscriptionDetails(subscription),
                ),
              ),
        ],
      ),
    );
  }

  Widget _buildPlansPage(BuildContext context) => SingleChildScrollView(
    physics: const BouncingScrollPhysics(),
    padding: const EdgeInsets.fromLTRB(20, 10, 20, 30),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        BusinessPageHeader(
          title: 'Membership plans',
          subtitle: 'Plans offered by this business to its customers',
          onSwitchToCustomer: widget.onSwitchToCustomer,
        ),
        const SizedBox(height: 16),
        BusinessSectionHeading(
          title: 'Your plans',
          subtitle: '${_plans.length} saved plans',
          action: widget.canManage ? 'Create plan' : null,
          onAction: widget.canManage ? _editPlan : null,
        ),
        const SizedBox(height: 10),
        if (_plans.isEmpty)
          const BusinessEmptyState(
            title: 'No business plans yet',
            message: 'Create a plan for your customers. This is separate from Subberry Basic Membership.',
          )
        else
          for (final plan in _plans)
            Card(
              child: ListTile(
                title: Text(plan.name),
                subtitle: Text(
                  '${formatBusinessCurrency(plan.price)} · ${plan.billingPeriod} · ${plan.duration}\n'
                  '${plan.enabled ? 'Available' : 'Paused'}'
                  '${plan.branches.isEmpty ? '' : ' · ${plan.branches.join(', ')}'}',
                ),
                isThreeLine: true,
                trailing: widget.canManage
                    ? IconButton(
                        tooltip: 'Edit ${plan.name}',
                        onPressed: () => _editPlan(plan),
                        icon: const Icon(Icons.edit_outlined),
                      )
                    : null,
              ),
            ),
      ],
    ),
  );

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

  Future<void> _showSubscriptionDetails(
    BusinessSubscription subscription,
  ) async {
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      backgroundColor: SubberryColors.canvas,
      builder: (sheetContext) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 4, 20, 20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                subscription.customer,
                style: Theme.of(sheetContext).textTheme.headlineMedium,
              ),
              const SizedBox(height: 5),
              Text(
                '${subscription.id} · ${subscription.business}',
                style: const TextStyle(
                  color: SubberryColors.muted,
                  fontSize: 12,
                ),
              ),
              const SizedBox(height: 15),
              Row(
                children: [
                  Expanded(
                    child: Text(
                      subscription.plan,
                      style: Theme.of(sheetContext).textTheme.titleMedium,
                    ),
                  ),
                  BusinessStatusBadge(label: subscription.status.label),
                ],
              ),
              const SizedBox(height: 16),
              _DetailRow(
                label: 'Membership price',
                value: formatBusinessCurrency(subscription.price),
              ),
              _DetailRow(
                label: 'Billing period',
                value: subscription.billingPeriod,
              ),
              _DetailRow(
                label: 'Started',
                value: formatBusinessDate(subscription.startDate),
              ),
              _DetailRow(
                label: 'Next renewal',
                value: formatBusinessDate(subscription.renewalDate),
              ),
              _DetailRow(
                label: 'Cancellation',
                value: subscription.cancellationDate == null
                    ? 'No cancellation scheduled'
                    : formatBusinessDate(subscription.cancellationDate!),
              ),
              const SizedBox(height: 15),
              const Text(
                'Membership and payment status are managed by the verified backend.',
                style: TextStyle(color: SubberryColors.muted, fontSize: 11),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _managePlans() async {
    if (!widget.canManage) return;
    await showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      backgroundColor: SubberryColors.canvas,
      builder: (sheetContext) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      'Membership plans',
                      style: Theme.of(sheetContext).textTheme.titleLarge,
                    ),
                  ),
                  FilledButton.icon(
                    onPressed: () {
                      Navigator.pop(sheetContext);
                      _editPlan();
                    },
                    icon: const Icon(Icons.add_rounded),
                    label: const Text('Add'),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              for (final plan in _plans)
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  title: Text(plan.name),
                  subtitle: Text(
                    '${formatBusinessCurrency(plan.price)} · '
                    '${plan.billingPeriod} · ${plan.duration}',
                  ),
                  trailing: IconButton(
                    tooltip: 'Edit ${plan.name}',
                    onPressed: () {
                      Navigator.pop(sheetContext);
                      _editPlan(plan);
                    },
                    icon: const Icon(Icons.edit_outlined),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _editPlan([BusinessMembershipPlan? plan]) async {
    if (!widget.canManage) return;
    final result = await showModalBottomSheet<BusinessMembershipPlan>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      backgroundColor: SubberryColors.canvas,
      builder: (_) => _MembershipPlanForm(plan: plan),
    );
    if (result == null || !mounted) return;
    final id = plan?.id.isNotEmpty == true
        ? plan!.id
        : 'plan-${DateTime.now().microsecondsSinceEpoch}';
    try {
      await FirestoreRepository.instance.saveBusinessPlan(
        businessId: widget.businessId!,
        planId: id,
        plan: result.copyWith(id: id),
      );
      if (_planFilter == plan?.name) {
        setState(() => _planFilter = result.name);
      }
    } on Object catch (error, stackTrace) {
      FlutterError.reportError(
        FlutterErrorDetails(
          exception: error,
          stack: stackTrace,
          library: 'Subberry business plan save',
        ),
      );
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text(
              'Plan could not be saved. Check your business access and try again.',
            ),
          ),
        );
      }
    }
  }
}

class _SubscriptionCard extends StatelessWidget {
  const _SubscriptionCard({required this.subscription, required this.onTap});

  final BusinessSubscription subscription;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Material(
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
                      subscription.customer,
                      style: Theme.of(context).textTheme.titleMedium,
                    ),
                  ),
                  BusinessStatusBadge(label: subscription.status.label),
                ],
              ),
              const SizedBox(height: 3),
              Text(
                '${subscription.id} · ${subscription.business}',
                style: const TextStyle(
                  color: SubberryColors.muted,
                  fontSize: 10,
                ),
              ),
              const Divider(height: 20),
              Row(
                children: [
                  Expanded(child: _CardDatum('Plan', subscription.plan)),
                  Expanded(
                    child: _CardDatum(
                      'Price',
                      formatBusinessCurrency(subscription.price),
                    ),
                  ),
                  Expanded(
                    child: _CardDatum('Billing', subscription.billingPeriod),
                  ),
                ],
              ),
              const SizedBox(height: 11),
              Row(
                children: [
                  Expanded(
                    child: _CardDatum(
                      'Start date',
                      formatBusinessDate(subscription.startDate),
                    ),
                  ),
                  Expanded(
                    child: _CardDatum(
                      'Renewal date',
                      formatBusinessDate(subscription.renewalDate),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              const Align(
                alignment: Alignment.centerRight,
                child: Text(
                  'View membership details  ›',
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
  }
}

class _CardDatum extends StatelessWidget {
  const _CardDatum(this.label, this.value);

  final String label;
  final String value;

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
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: const TextStyle(
          color: SubberryColors.ink,
          fontSize: 11,
          fontWeight: FontWeight.w600,
        ),
      ),
    ],
  );
}

class _DetailRow extends StatelessWidget {
  const _DetailRow({required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 6),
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
          style: const TextStyle(
            color: SubberryColors.ink,
            fontSize: 12,
            fontWeight: FontWeight.w600,
          ),
        ),
      ],
    ),
  );
}

class _MembershipPlanForm extends StatefulWidget {
  const _MembershipPlanForm({this.plan});

  final BusinessMembershipPlan? plan;

  @override
  State<_MembershipPlanForm> createState() => _MembershipPlanFormState();
}

class _MembershipPlanFormState extends State<_MembershipPlanForm> {
  final _formKey = GlobalKey<FormState>();
  late final _nameController = TextEditingController(
    text: widget.plan?.name ?? '',
  );
  late final _priceController = TextEditingController(
    text: widget.plan?.price.toString() ?? '299',
  );
  late final _descriptionController = TextEditingController(
    text: widget.plan?.description ?? '',
  );
  late final _benefitsController = TextEditingController(
    text: widget.plan?.benefits.join('\n') ?? '',
  );
  late String _billingPeriod = widget.plan?.billingPeriod ?? 'Monthly';
  late bool _enabled = widget.plan?.enabled ?? true;

  @override
  void dispose() {
    _nameController.dispose();
    _priceController.dispose();
    _descriptionController.dispose();
    _benefitsController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final bottom = MediaQuery.viewInsetsOf(context).bottom;
    return SafeArea(
      child: Padding(
        padding: EdgeInsets.fromLTRB(20, 0, 20, bottom + 20),
        child: SingleChildScrollView(
          child: Form(
            key: _formKey,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  widget.plan == null ? 'Add membership plan' : 'Edit plan',
                  style: Theme.of(context).textTheme.titleLarge,
                ),
                const SizedBox(height: 15),
                TextFormField(
                  controller: _nameController,
                  decoration: businessInputDecoration('Plan name'),
                  validator: (value) => value == null || value.trim().isEmpty
                      ? 'Enter a plan name.'
                      : null,
                ),
                const SizedBox(height: 10),
                TextFormField(
                  controller: _priceController,
                  keyboardType: TextInputType.number,
                  decoration: businessInputDecoration(
                    'Price',
                    prefixIcon: const Icon(Icons.currency_rupee_rounded),
                  ),
                  validator: (value) {
                    final price = int.tryParse(value ?? '');
                    return price == null || price <= 0
                        ? 'Enter a valid price.'
                        : null;
                  },
                ),
                const SizedBox(height: 10),
                TextFormField(
                  controller: _descriptionController,
                  maxLines: 3,
                  decoration: businessInputDecoration('Plan description'),
                ),
                const SizedBox(height: 10),
                TextFormField(
                  controller: _benefitsController,
                  maxLines: 3,
                  decoration: businessInputDecoration(
                    'Benefits',
                    hint: 'One benefit per line',
                  ),
                ),
                const SizedBox(height: 10),
                DropdownButtonFormField<String>(
                  initialValue: _billingPeriod,
                  decoration: businessInputDecoration('Billing period'),
                  items: const [
                    DropdownMenuItem(value: 'Monthly', child: Text('Monthly')),
                    DropdownMenuItem(
                      value: 'Quarterly',
                      child: Text('Quarterly'),
                    ),
                    DropdownMenuItem(value: 'Yearly', child: Text('Yearly')),
                  ],
                  onChanged: (value) =>
                      setState(() => _billingPeriod = value ?? 'Monthly'),
                ),
                const SizedBox(height: 10),
                const ListTile(
                  contentPadding: EdgeInsets.zero,
                  title: Text('Branch'),
                  subtitle: Text('Hyderabad'),
                  leading: Icon(Icons.location_on_outlined),
                ),
                SwitchListTile.adaptive(
                  contentPadding: EdgeInsets.zero,
                  title: const Text('Plan available'),
                  value: _enabled,
                  onChanged: (value) => setState(() => _enabled = value),
                ),
                const SizedBox(height: 8),
                SizedBox(
                  width: double.infinity,
                  child: OutlinedButton(
                    onPressed: _preview,
                    child: const Text('Preview plan'),
                  ),
                ),
                SizedBox(
                  width: double.infinity,
                  child: FilledButton(
                    onPressed: _save,
                    child: const Text('Save plan'),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  void _save() {
    if (!_formKey.currentState!.validate()) return;
    final duration = switch (_billingPeriod) {
      'Quarterly' => '3 months',
      'Yearly' => '12 months',
      _ => '1 month',
    };
    Navigator.pop(
      context,
      BusinessMembershipPlan(
        id: widget.plan?.id ?? '',
        name: _nameController.text.trim(),
        price: int.parse(_priceController.text.trim()),
        billingPeriod: _billingPeriod,
        duration: duration,
        enabled: _enabled,
        description: _descriptionController.text.trim(),
        benefits: _benefitsController.text
            .split('\n')
            .map((benefit) => benefit.trim())
            .where((benefit) => benefit.isNotEmpty)
            .toList(growable: false),
        branches: const ['Hyderabad'],
      ),
    );
  }

  Future<void> _preview() => showDialog<void>(
    context: context,
    builder: (context) => AlertDialog(
      title: Text(
        _nameController.text.trim().isEmpty
            ? 'Membership plan preview'
            : _nameController.text.trim(),
      ),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              '${_priceController.text.trim().isEmpty ? '—' : formatBusinessCurrency(int.tryParse(_priceController.text.trim()) ?? 0)} · $_billingPeriod',
            ),
            const SizedBox(height: 8),
            Text(_descriptionController.text.trim()),
            const SizedBox(height: 8),
            const Text('Hyderabad'),
            for (final benefit
                in _benefitsController.text
                    .split('\n')
                    .map((item) => item.trim())
                    .where((item) => item.isNotEmpty))
              Padding(
                padding: const EdgeInsets.only(top: 5),
                child: Text('• $benefit'),
              ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Close preview'),
        ),
      ],
    ),
  );
}
