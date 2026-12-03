import 'package:material_ui/material_ui.dart';

import '../data/mock_data.dart';
import '../design/subberry_theme.dart';
import '../models/business_access.dart';

typedef BusinessRegistrationSubmitter =
    Future<BusinessWorkspaceResolution> Function(Map<String, String> values);

class BusinessOnboardingScreen extends StatefulWidget {
  const BusinessOnboardingScreen({
    super.key,
    required this.resolution,
    required this.onSubmit,
    required this.onRefresh,
    required this.onApproved,
    required this.onSignOut,
  });

  final BusinessWorkspaceResolution resolution;
  final BusinessRegistrationSubmitter onSubmit;
  final Future<BusinessWorkspaceResolution> Function() onRefresh;
  final Future<void> Function() onApproved;
  final VoidCallback onSignOut;

  @override
  State<BusinessOnboardingScreen> createState() =>
      _BusinessOnboardingScreenState();
}

class _BusinessOnboardingScreenState extends State<BusinessOnboardingScreen> {
  final _formKey = GlobalKey<FormState>();
  late final TextEditingController _businessName;
  late final TextEditingController _description;
  late final TextEditingController _businessEmail;
  late final TextEditingController _businessPhone;
  late final TextEditingController _ownerName;
  late final TextEditingController _registeredAddress;
  late final TextEditingController _operatingAddress;
  late final TextEditingController _gstin;
  late BusinessWorkspaceResolution _resolution;
  String? _category;
  String? _error;
  bool _editing = false;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    _resolution = widget.resolution;
    final business = _resolution.business;
    _businessName = TextEditingController(text: _field(business, 'name'));
    _description = TextEditingController(text: _field(business, 'about'));
    _businessEmail = TextEditingController(
      text: _field(business, 'contactEmail'),
    );
    _businessPhone = TextEditingController(text: _field(business, 'phone'));
    _ownerName = TextEditingController(text: _field(business, 'ownerName'));
    _registeredAddress = TextEditingController(
      text: _field(business, 'registeredAddress'),
    );
    _operatingAddress = TextEditingController(
      text: _field(business, 'address', fallback: subberryDefaultLocation),
    );
    _gstin = TextEditingController(text: _field(business, 'gstin'));
    final category = _field(business, 'category');
    _category = businessCategories.any((item) => item.name == category)
        ? category
        : null;
    _editing =
        _resolution.status == BusinessWorkspaceStatus.registrationRequired ||
        _resolution.status == BusinessWorkspaceStatus.rejected;
  }

  @override
  void didUpdateWidget(covariant BusinessOnboardingScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.resolution != widget.resolution) {
      _resolution = widget.resolution;
      _error = null;
      _editing =
          _resolution.status == BusinessWorkspaceStatus.registrationRequired ||
          _resolution.status == BusinessWorkspaceStatus.rejected;
    }
  }

  @override
  void dispose() {
    _businessName.dispose();
    _description.dispose();
    _businessEmail.dispose();
    _businessPhone.dispose();
    _ownerName.dispose();
    _registeredAddress.dispose();
    _operatingAddress.dispose();
    _gstin.dispose();
    super.dispose();
  }

  String _field(Map<String, dynamic> data, String key, {String fallback = ''}) {
    final value = data[key];
    return value is String && value.trim().isNotEmpty ? value.trim() : fallback;
  }

  Future<void> _refreshStatus() async {
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      final resolution = await widget.onRefresh();
      if (!mounted) return;
      if (resolution.status == BusinessWorkspaceStatus.approved) {
        await widget.onApproved();
        return;
      }
      setState(() {
        _resolution = resolution;
        _saving = false;
      });
    } on Object catch (error, stackTrace) {
      FlutterError.reportError(
        FlutterErrorDetails(
          exception: error,
          stack: stackTrace,
          library: 'Subberry business application status',
        ),
      );
      if (mounted) {
        setState(() {
          _error = error.toString();
          _saving = false;
        });
      }
    }
  }

  Future<void> _submit() async {
    if (!(_formKey.currentState?.validate() ?? false) || _category == null) {
      return;
    }
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      final resolution = await widget.onSubmit({
        'businessName': _businessName.text.trim(),
        'category': _category!,
        'description': _description.text.trim(),
        'businessEmail': _businessEmail.text.trim(),
        'businessPhone': _businessPhone.text.trim(),
        'ownerName': _ownerName.text.trim(),
        'registeredAddress': _registeredAddress.text.trim(),
        'operatingAddress': _operatingAddress.text.trim(),
        'gstin': _gstin.text.trim(),
      });
      if (!mounted) return;
      setState(() {
        _resolution = resolution;
        _editing = false;
        _saving = false;
      });
    } on Object catch (error, stackTrace) {
      FlutterError.reportError(
        FlutterErrorDetails(
          exception: error,
          stack: stackTrace,
          library: 'Subberry business registration',
        ),
      );
      if (mounted) {
        setState(() {
          _error = error.toString();
          _saving = false;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: SubberryColors.canvas,
      appBar: AppBar(
        title: const Text('Business workspace'),
        actions: [
          TextButton(
            onPressed: widget.onSignOut,
            child: const Text('Sign out'),
          ),
        ],
      ),
      body: SafeArea(child: _editing ? _registrationForm() : _statusView()),
    );
  }

  Widget _statusView() {
    final (title, message, icon) = switch (_resolution.status) {
      BusinessWorkspaceStatus.pending => (
        'Pending verification',
        'Your business registration has been received. The Subberry team must approve it before workspace access is enabled.',
        Icons.hourglass_top_rounded,
      ),
      BusinessWorkspaceStatus.rejected => (
        'More information needed',
        _resolution.message ?? 'Your registration was not approved. Update the details and submit it again.',
        Icons.info_outline_rounded,
      ),
      BusinessWorkspaceStatus.suspended => (
        'Workspace unavailable',
        _resolution.message ?? 'This business workspace is suspended. Contact Subberry support for assistance.',
        Icons.block_rounded,
      ),
      BusinessWorkspaceStatus.authorizationRepairRequired => (
        'Business access needs review',
        _resolution.message ?? 'An authorized administrator must verify the ownership record for this account.',
        Icons.admin_panel_settings_outlined,
      ),
      _ => (
        'Business registration',
        'Register your business to request a Subberry workspace.',
        Icons.storefront_outlined,
      ),
    };

    return ListView(
      padding: const EdgeInsets.all(24),
      children: [
        const SizedBox(height: 32),
        Icon(icon, size: 44, color: SubberryColors.berry),
        const SizedBox(height: 18),
        Text(
          title,
          textAlign: TextAlign.center,
          style: Theme.of(context).textTheme.headlineSmall,
        ),
        const SizedBox(height: 10),
        Text(
          message,
          textAlign: TextAlign.center,
          style: const TextStyle(
            color: SubberryColors.muted,
            fontSize: 13,
            height: 1.5,
          ),
        ),
        if (_resolution.business.isNotEmpty) ...[
          const SizedBox(height: 16),
          Text(
            _field(_resolution.business, 'name'),
            textAlign: TextAlign.center,
            style: const TextStyle(
              color: SubberryColors.ink,
              fontSize: 15,
              fontWeight: FontWeight.w700,
            ),
          ),
        ],
        if (_error != null) ...[
          const SizedBox(height: 14),
          Text(
            _error!,
            textAlign: TextAlign.center,
            style: const TextStyle(color: Color(0xFF813A45), fontSize: 12),
          ),
        ],
        const SizedBox(height: 24),
        if (_resolution.status == BusinessWorkspaceStatus.pending) ...[
          FilledButton.icon(
            onPressed: _saving ? null : _refreshStatus,
            icon: const Icon(Icons.refresh_rounded),
            label: const Text('Check verification status'),
          ),
          TextButton(
            onPressed: _saving ? null : () => setState(() => _editing = true),
            child: const Text('Update registration details'),
          ),
        ] else if (_resolution.status == BusinessWorkspaceStatus.rejected) ...[
          FilledButton(
            onPressed: _saving ? null : () => setState(() => _editing = true),
            child: const Text('Update and resubmit'),
          ),
        ] else if (_resolution.status ==
            BusinessWorkspaceStatus.registrationRequired) ...[
          FilledButton(
            onPressed: () => setState(() => _editing = true),
            child: const Text('Register your business'),
          ),
        ] else ...[
          OutlinedButton.icon(
            onPressed: _saving ? null : _refreshStatus,
            icon: const Icon(Icons.refresh_rounded),
            label: const Text('Retry access check'),
          ),
        ],
        if (_saving) ...[
          const SizedBox(height: 16),
          const Center(child: CircularProgressIndicator()),
        ],
      ],
    );
  }

  Widget _registrationForm() {
    return Form(
      key: _formKey,
      child: ListView(
        padding: const EdgeInsets.fromLTRB(20, 12, 20, 28),
        children: [
          Text(
            _resolution.status == BusinessWorkspaceStatus.rejected
                ? 'Update business registration'
                : 'Register your business',
            style: Theme.of(context).textTheme.headlineSmall,
          ),
          if (_resolution.status == BusinessWorkspaceStatus.rejected &&
              _resolution.message != null) ...[
            const SizedBox(height: 8),
            Text(
              _resolution.message!,
              style: const TextStyle(color: Color(0xFF813A45), fontSize: 12),
            ),
          ],
          const SizedBox(height: 6),
          const Text(
            'Your business stays unpublished until verification is complete.',
            style: TextStyle(color: SubberryColors.muted, fontSize: 12),
          ),
          const SizedBox(height: 20),
          _textField(
            controller: _businessName,
            label: 'Business name',
            validator: _required,
          ),
          const SizedBox(height: 14),
          DropdownButtonFormField<String>(
            initialValue: _category,
            decoration: _decoration('Business category'),
            items: [
              for (final category in businessCategories)
                DropdownMenuItem(
                  value: category.name,
                  child: Text(category.name),
                ),
            ],
            onChanged: _saving
                ? null
                : (value) => setState(() => _category = value),
            validator: (value) => value == null ? 'Select a category.' : null,
          ),
          const SizedBox(height: 14),
          _textField(
            controller: _description,
            label: 'Business description',
            maxLines: 3,
            validator: _required,
          ),
          const SizedBox(height: 14),
          _textField(
            controller: _businessEmail,
            label: 'Business email',
            keyboardType: TextInputType.emailAddress,
            validator: (value) {
              final requiredError = _required(value);
              if (requiredError != null) return requiredError;
              return RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s]+$')
                      .hasMatch(value!.trim())
                  ? null
                  : 'Enter a valid email address.';
            },
          ),
          const SizedBox(height: 14),
          _textField(
            controller: _businessPhone,
            label: 'Business mobile number',
            keyboardType: TextInputType.phone,
            validator: (value) {
              final requiredError = _required(value);
              if (requiredError != null) return requiredError;
              return RegExp(r'^[+0-9() -]{7,20}$').hasMatch(value!.trim())
                  ? null
                  : 'Enter a valid phone number.';
            },
          ),
          const SizedBox(height: 14),
          _textField(
            controller: _ownerName,
            label: 'Owner / authorised representative',
            validator: _required,
          ),
          const SizedBox(height: 14),
          _textField(
            controller: _registeredAddress,
            label: 'Registered business address',
            maxLines: 2,
            validator: _required,
          ),
          const SizedBox(height: 14),
          _textField(
            controller: _operatingAddress,
            label: 'Hyderabad operating address',
            maxLines: 2,
            validator: _required,
          ),
          const SizedBox(height: 14),
          _textField(controller: _gstin, label: 'GSTIN (optional)'),
          const SizedBox(height: 12),
          const Text(
            'Business document and logo uploads are not configured in this app yet. They must be added before document-based verification can be completed.',
            style: TextStyle(
              color: SubberryColors.muted,
              fontSize: 11,
              height: 1.4,
            ),
          ),
          if (_error != null) ...[
            const SizedBox(height: 14),
            Text(
              _error!,
              style: const TextStyle(color: Color(0xFF813A45), fontSize: 12),
            ),
          ],
          const SizedBox(height: 22),
          FilledButton(
            onPressed: _saving ? null : _submit,
            child: _saving
                ? const SizedBox(
                    width: 20,
                    height: 20,
                    child: CircularProgressIndicator(
                      strokeWidth: 2,
                      color: Colors.white,
                    ),
                  )
                : const Text('Submit for verification'),
          ),
          if (_resolution.status == BusinessWorkspaceStatus.pending)
            TextButton(
              onPressed: _saving
                  ? null
                  : () => setState(() => _editing = false),
              child: const Text('Back to verification status'),
            ),
        ],
      ),
    );
  }

  String? _required(String? value) =>
      value == null || value.trim().isEmpty ? 'This field is required.' : null;

  InputDecoration _decoration(String label) => InputDecoration(
    labelText: label,
    filled: true,
    fillColor: SubberryColors.paper,
    border: OutlineInputBorder(borderRadius: BorderRadius.circular(14)),
  );

  Widget _textField({
    required TextEditingController controller,
    required String label,
    String? Function(String?)? validator,
    int maxLines = 1,
    TextInputType? keyboardType,
  }) => TextFormField(
    controller: controller,
    enabled: !_saving,
    maxLines: maxLines,
    keyboardType: keyboardType,
    validator: validator,
    decoration: _decoration(label),
  );
}
