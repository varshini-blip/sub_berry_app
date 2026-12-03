import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../design/subberry_theme.dart';
import '../services/firestore_repository.dart';
import 'business_module_components.dart';

class BusinessProfileScreen extends StatefulWidget {
  const BusinessProfileScreen({
    super.key,
    required this.businessId,
    required this.canEdit,
  });

  final String? businessId;
  final bool canEdit;

  @override
  State<BusinessProfileScreen> createState() => _BusinessProfileScreenState();
}

class _BusinessProfileScreenState extends State<BusinessProfileScreen> {
  final _formKey = GlobalKey<FormState>();
  final _name = TextEditingController();
  final _category = TextEditingController();
  final _description = TextEditingController();
  final _address = TextEditingController();
  final _imageUrl = TextEditingController();
  final _phone = TextEditingController();
  final _email = TextEditingController();
  final _weekdayHours = TextEditingController();
  final _saturdayHours = TextEditingController();
  final _sundayHours = TextEditingController();
  Map<String, String> _openingHours = const {};
  StreamSubscription<FirestoreDocument?>? _listener;
  bool _loading = true;
  bool _saving = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _watchProfile();
  }

  @override
  void didUpdateWidget(covariant BusinessProfileScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.businessId != widget.businessId) _watchProfile();
  }

  @override
  void dispose() {
    unawaited(_listener?.cancel());
    _name.dispose();
    _category.dispose();
    _description.dispose();
    _address.dispose();
    _imageUrl.dispose();
    _phone.dispose();
    _email.dispose();
    _weekdayHours.dispose();
    _saturdayHours.dispose();
    _sundayHours.dispose();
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
    _listener = FirestoreRepository.instance
        .watchBusinessRecord(id)
        .timeout(const Duration(seconds: 15))
        .listen(
          (document) {
            if (!mounted) return;
            final data = document?.data ?? const <String, dynamic>{};
            _name.text = data['name']?.toString() ?? '';
            _category.text = data['category']?.toString() ?? '';
            _description.text = data['about']?.toString() ?? '';
            _address.text = data['address']?.toString() ?? '';
            _imageUrl.text = data['imageUrl']?.toString() ?? '';
            _phone.text = data['phone']?.toString() ?? '';
            _email.text = data['contactEmail']?.toString() ?? '';
            final hours = data['openingHours'];
            _openingHours = hours is Map
                ? {
                    for (final entry in hours.entries)
                      if (entry.key is String && entry.value is String)
                        entry.key as String: entry.value as String,
                  }
                : const {};
            _weekdayHours.text = hours is Map
                ? hours['Mon – Fri']?.toString() ?? ''
                : '';
            _saturdayHours.text = hours is Map
                ? hours['Saturday']?.toString() ?? ''
                : '';
            _sundayHours.text = hours is Map
                ? hours['Sunday']?.toString() ?? ''
                : '';
            setState(() {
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
        );
  }

  Future<void> _save() async {
    if (!_formKey.currentState!.validate()) return;
    final id = widget.businessId;
    if (id == null || !widget.canEdit) return;
    setState(() => _saving = true);
    try {
      await FirestoreRepository.instance.updateBusinessProfile(
        businessId: id,
        name: _name.text,
        category: _category.text,
        about: _description.text,
        address: _address.text,
        imageUrl: _imageUrl.text,
        phone: _phone.text,
        contactEmail: _email.text,
        openingHours: {
          ..._openingHours,
          'Mon – Fri': _weekdayHours.text.trim(),
          'Saturday': _saturdayHours.text.trim(),
          'Sunday': _sundayHours.text.trim(),
        },
      );
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Business profile updated.')),
        );
      }
    } on Object catch (error, stackTrace) {
      FlutterError.reportError(
        FlutterErrorDetails(
          exception: error,
          stack: stackTrace,
          library: 'Subberry business profile',
        ),
      );
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text(
              'Profile could not be saved. Check your business access and try again.',
            ),
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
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
    return SingleChildScrollView(
      physics: const BouncingScrollPhysics(),
      padding: const EdgeInsets.fromLTRB(20, 10, 20, 30),
      child: Form(
        key: _formKey,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const BusinessPageHeader(
              title: 'Business profile',
              subtitle: 'Business details and the Hyderabad operating branch',
              onSwitchToCustomer: _ignoreModeSwitch,
            ),
            const SizedBox(height: 17),
            _field(_name, 'Business name'),
            _field(_category, 'Business category'),
            _field(_description, 'Description', maxLines: 3),
            _field(_address, 'Hyderabad branch address'),
            _field(_imageUrl, 'Business logo / image URL'),
            _field(_phone, 'Contact phone'),
            _field(_email, 'Contact email'),
            _field(_weekdayHours, 'Hours · Monday to Friday'),
            _field(_saturdayHours, 'Hours · Saturday'),
            _field(_sundayHours, 'Hours · Sunday'),
            const SizedBox(height: 8),
            const ListTile(
              contentPadding: EdgeInsets.zero,
              leading: Icon(Icons.location_city_rounded),
              title: Text('Operating branch'),
              subtitle: Text(
                'Hyderabad only. Additional branches are not enabled.',
              ),
            ),
            const SizedBox(height: 10),
            if (widget.canEdit)
              SizedBox(
                width: double.infinity,
                child: FilledButton(
                  onPressed: _saving ? null : _save,
                  child: _saving
                      ? const SizedBox(
                          width: 18,
                          height: 18,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : const Text('Save business profile'),
                ),
              )
            else
              const Text(
                'Only business owners, admins or managers can edit this profile.',
                style: TextStyle(color: SubberryColors.muted, fontSize: 11),
              ),
            const SizedBox(height: 16),
            const BusinessEmptyState(
              title: 'Business preferences unavailable',
              message: 'Notification and account preference storage is not configured for this business.',
            ),
          ],
        ),
      ),
    );
  }

  Widget _field(
    TextEditingController controller,
    String label, {
    int maxLines = 1,
  }) => Padding(
    padding: const EdgeInsets.only(bottom: 10),
    child: TextFormField(
      controller: controller,
      readOnly: !widget.canEdit,
      maxLines: maxLines,
      decoration: businessInputDecoration(label),
      validator: label == 'Business name' || label == 'Business category'
          ? (value) => value == null || value.trim().isEmpty
                ? 'This field is required.'
                : null
          : null,
    ),
  );
}

void _ignoreModeSwitch() {}
