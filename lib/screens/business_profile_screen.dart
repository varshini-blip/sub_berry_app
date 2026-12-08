import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../design/subberry_theme.dart';
import '../services/firestore_repository.dart';
import 'business_module_components.dart';

class BusinessProfileScreen extends StatefulWidget {
  const BusinessProfileScreen({
    super.key,
    required this.businessId,
    this.onEditDetails,
    this.repository,
    this.onBack,
  });

  final String? businessId;
  final ValueChanged<Map<String, dynamic>>? onEditDetails;
  final FirestoreRepository? repository;
  final VoidCallback? onBack;

  @override
  State<BusinessProfileScreen> createState() => _BusinessProfileScreenState();
}

class _BusinessProfileScreenState extends State<BusinessProfileScreen> {
  Map<String, dynamic> _details = const {};
  StreamSubscription<FirestoreDocument?>? _listener;
  bool _loading = true;
  String? _error;

  FirestoreRepository get _repository =>
      widget.repository ?? FirestoreRepository.instance;

  @override
  void initState() {
    super.initState();
    _watchProfile();
  }

  @override
  void didUpdateWidget(covariant BusinessProfileScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.businessId != widget.businessId ||
        oldWidget.repository != widget.repository) {
      _watchProfile();
    }
  }

  @override
  void dispose() {
    unawaited(_listener?.cancel());
    super.dispose();
  }

  void _watchProfile() {
    unawaited(_listener?.cancel());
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
    });
    _listener = _repository
        .watchBusinessRecord(id)
        .listen(
          (document) {
            if (!mounted) return;
            setState(() {
              _details = document?.data ?? const {};
              _loading = false;
              _error = document == null
                  ? 'Business profile was not found.'
                  : null;
            });
          },
          onError: (Object error) {
            if (!mounted) return;
            setState(() {
              _loading = false;
              _error = 'Business profile could not be loaded.';
            });
          },
          onDone: () {
            if (!mounted || !_loading) return;
            setState(() {
              _loading = false;
              _error = 'No business profile data was returned.';
            });
          },
        );
  }

  @override
  Widget build(BuildContext context) {
    if (_loading) {
      return const Center(child: CircularProgressIndicator());
    }
    if (_error != null) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              BusinessEmptyState(
                title: 'Business profile unavailable',
                message: _error!,
              ),
              TextButton.icon(
                onPressed: _watchProfile,
                icon: const Icon(Icons.refresh_rounded),
                label: const Text('Retry'),
              ),
            ],
          ),
        ),
      );
    }
    final hours = _details['openingHours'];
    final openingHours = hours is Map ? hours : const {};
    return SingleChildScrollView(
      physics: const BouncingScrollPhysics(),
      padding: const EdgeInsets.fromLTRB(20, 10, 20, 30),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          BusinessPageHeader(
            title: 'Business profile',
            subtitle: 'Business details and the Hyderabad operating branch',
            onSwitchToCustomer: _ignoreModeSwitch,
            onBack: widget.onBack,
          ),
          const SizedBox(height: 18),
          _detailGroup([
            _detail('Business name', _details['name']),
            _detail('Business category', _details['category']),
            _detail('Description', _details['about']),
            _detail('Hyderabad branch address', _details['address']),
            _detail('Business logo / image URL', _details['imageUrl']),
          ]),
          const SizedBox(height: 12),
          _detailGroup([
            _detail('Contact phone', _details['phone']),
            _detail('Contact email', _details['contactEmail']),
          ]),
          const SizedBox(height: 12),
          _detailGroup([
            _detail('Hours · Monday to Friday', openingHours['Mon – Fri']),
            _detail('Hours · Saturday', openingHours['Saturday']),
            _detail('Hours · Sunday', openingHours['Sunday']),
          ]),
          const SizedBox(height: 12),
          const ListTile(
            contentPadding: EdgeInsets.zero,
            leading: Icon(Icons.location_city_rounded),
            title: Text('Operating branch'),
            subtitle: Text(
              'Hyderabad only. Additional branches are not enabled.',
            ),
          ),
          if (widget.onEditDetails case final editDetails?) ...[
            const SizedBox(height: 12),
            OutlinedButton.icon(
              onPressed: () => editDetails(_details),
              icon: const Icon(Icons.edit_outlined),
              label: const Text('Edit Details'),
            ),
          ],
        ],
      ),
    );
  }

  Widget _detailGroup(List<Widget> details) => Container(
    decoration: SubberryStyles.card,
    padding: const EdgeInsets.symmetric(horizontal: 16),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (final (index, detail) in details.indexed) ...[
          if (index > 0) const Divider(height: 1),
          detail,
        ],
      ],
    ),
  );

  Widget _detail(String label, Object? value) {
    final text = value?.toString().trim() ?? '';
    final theme = Theme.of(context).textTheme;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            label,
            style: theme.labelMedium?.copyWith(color: SubberryColors.muted),
          ),
          const SizedBox(height: 3),
          Text(text.isEmpty ? '—' : text, style: theme.bodyLarge),
        ],
      ),
    );
  }
}

void _ignoreModeSwitch() {}
