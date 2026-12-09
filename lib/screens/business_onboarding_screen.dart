import 'dart:async';

import 'package:file_selector/file_selector.dart';
import 'package:material_ui/material_ui.dart';

import '../data/mock_data.dart';
import '../design/subberry_theme.dart';
import '../models/business_access.dart';
import '../models/business_kyc.dart';
import '../models/business_logo.dart';
import 'business_kyc_screen.dart';

typedef BusinessRegistrationSubmitter =
    Future<BusinessWorkspaceResolution> Function(
      Map<String, String> values,
      Map<BusinessKycKind, BusinessKycDocument> documents,
      Map<String, String> kycDetails,
      BusinessLogo? logo,
    );

class BusinessOnboardingScreen extends StatefulWidget {
  const BusinessOnboardingScreen({
    super.key,
    required this.resolution,
    required this.onSubmit,
    required this.onRefresh,
    required this.onApproved,
    required this.onSignOut,
    this.onSaveDetails,
    this.onViewDocument,
    this.watchApproval = false,
    this.initialBusinessPhone,
    this.initialBusinessName,
    this.openRegistrationForm = false,
    this.username,
    this.editingProfile = false,
    this.pickLogo = _pickBusinessLogo,
  });

  final BusinessWorkspaceResolution resolution;
  final BusinessRegistrationSubmitter onSubmit;
  final Future<BusinessWorkspaceResolution> Function() onRefresh;
  final Future<void> Function() onApproved;
  final VoidCallback onSignOut;
  final Future<void> Function(Map<String, String>)? onSaveDetails;
  final Future<Uri> Function(BusinessKycKind kind)? onViewDocument;
  final bool watchApproval;
  final String? initialBusinessPhone;
  final String? initialBusinessName;
  final bool openRegistrationForm;
  final String? username;
  final bool editingProfile;
  final Future<XFile?> Function() pickLogo;

  @override
  State<BusinessOnboardingScreen> createState() =>
      _BusinessOnboardingScreenState();
}

Future<XFile?> _pickBusinessLogo() => openFile(
  acceptedTypeGroups: const [
    XTypeGroup(
      label: 'Business logo',
      extensions: ['jpg', 'jpeg', 'png'],
      mimeTypes: ['image/jpeg', 'image/png'],
      uniformTypeIdentifiers: ['public.jpeg', 'public.png'],
    ),
  ],
);

class _BusinessOnboardingScreenState extends State<BusinessOnboardingScreen> {
  final _formKey = GlobalKey<FormState>();
  late final TextEditingController _businessName;
  late final TextEditingController _pan;
  late final TextEditingController _businessEmail;
  late final TextEditingController _businessPhone;
  late final TextEditingController _ownerName;
  late final TextEditingController _registeredAddress;
  late final TextEditingController _gstin;
  late BusinessWorkspaceResolution _resolution;
  String? _category;
  String? _error;
  bool _editing = false;
  bool _saving = false;
  Timer? _approvalTimer;
  bool _checkingStatus = false;
  BusinessLogo? _logo;
  String? _logoError;

  @override
  void initState() {
    super.initState();
    _resolution = widget.resolution;
    final business = _resolution.business;
    _businessName = TextEditingController(
      text: _field(
        business,
        'name',
        fallback: widget.initialBusinessName ?? '',
      ),
    );
    _businessEmail = TextEditingController(
      text: _field(business, 'contactEmail'),
    );
    _businessPhone = TextEditingController(
      text: _field(
        business,
        'phone',
        fallback: widget.initialBusinessPhone ?? '',
      ),
    );
    _ownerName = TextEditingController(text: _field(business, 'ownerName'));
    _registeredAddress = TextEditingController(
      text: _field(business, 'registeredAddress'),
    );
    final savedPan = _resolution.registrationPan;
    _pan = TextEditingController(
      text: widget.editingProfile && isValidBusinessPan(savedPan)
          ? savedPan
          : null,
    );
    _gstin = TextEditingController(text: _field(business, 'gstin'));
    final category = _field(business, 'category');
    _category = businessCategories.any((item) => item.name == category)
        ? category
        : null;
    _editing =
        widget.editingProfile ||
        (widget.openRegistrationForm &&
            _resolution.status == BusinessWorkspaceStatus.registrationRequired);
    if (widget.watchApproval) {
      _approvalTimer = Timer.periodic(const Duration(seconds: 15), (_) {
        if (!_editing &&
            _resolution.status == BusinessWorkspaceStatus.pending) {
          unawaited(_refreshStatus(quiet: true));
        }
      });
    }
  }

  @override
  void didUpdateWidget(covariant BusinessOnboardingScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.resolution != widget.resolution) {
      final previousStatus = _resolution.status;
      _resolution = widget.resolution;
      _error = null;
      if (previousStatus != _resolution.status) {
        _editing =
            widget.openRegistrationForm &&
            _resolution.status == BusinessWorkspaceStatus.registrationRequired;
      }
    }
  }

  @override
  void dispose() {
    _approvalTimer?.cancel();
    _businessName.dispose();
    _pan.dispose();
    _businessEmail.dispose();
    _businessPhone.dispose();
    _ownerName.dispose();
    _registeredAddress.dispose();
    _gstin.dispose();
    super.dispose();
  }

  String _field(Map<String, dynamic> data, String key, {String fallback = ''}) {
    final value = data[key];
    return value is String && value.trim().isNotEmpty ? value.trim() : fallback;
  }

  Future<void> _refreshStatus({bool quiet = false}) async {
    if (_checkingStatus || _saving) return;
    _checkingStatus = true;
    if (!quiet) {
      setState(() {
        _saving = true;
        _error = null;
      });
    }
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
        if (resolution.status != BusinessWorkspaceStatus.registrationRequired &&
            resolution.status != BusinessWorkspaceStatus.rejected) {
          _editing = false;
        }
      });
    } on Object catch (error, stackTrace) {
      if (quiet) return;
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
    } finally {
      _checkingStatus = false;
    }
  }

  Future<void> _submit() async {
    if (_saving || ModalRoute.isCurrentOf(context) == false) return;
    FocusScope.of(context).unfocus();
    final invalidFields = _formKey.currentState!.validateGranularly();
    if (invalidFields.isNotEmpty || (_logoRequired && _logo == null)) {
      if (_logoRequired && _logo == null) {
        setState(() => _logoError = 'Choose a business logo to continue.');
      }
      if (invalidFields.isEmpty) return;
      final firstInvalid = invalidFields.first;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted || !firstInvalid.mounted) return;
        unawaited(
          Scrollable.ensureVisible(
            firstInvalid.context,
            alignment: .15,
            duration: const Duration(milliseconds: 220),
          ),
        );
      });
      return;
    }
    if (_resolution.businessId?.trim().isNotEmpty != true) {
      await _refreshStatus();
      if (!mounted || !_editing || _error != null) return;
    }
    final businessId = _resolution.businessId?.trim();
    if (businessId == null || businessId.isEmpty) {
      setState(() {
        _error =
            'Could not load your Business ID. Tap Continue to KYC to retry.';
      });
      return;
    }
    final values = {
      'businessName': _businessName.text.trim(),
      'category': _category!,
      'businessRegistrationId': businessId,
      'pan': _pan.text.trim().toUpperCase(),
      'businessEmail': _businessEmail.text.trim(),
      'businessPhone': _businessPhone.text.trim(),
      'ownerName': _ownerName.text.trim(),
      'registeredAddress': _registeredAddress.text.trim(),
      'operatingAddress': _field(
        _resolution.business,
        'address',
        fallback: subberryDefaultLocation,
      ),
      'gstin': _gstin.text.trim(),
    };
    final saveDetails = widget.onSaveDetails;
    if (saveDetails != null) {
      setState(() {
        _saving = true;
        _error = null;
      });
      try {
        await saveDetails(values);
      } catch (error) {
        if (mounted) setState(() => _error = error.toString());
        return;
      } finally {
        if (mounted) setState(() => _saving = false);
      }
      if (!mounted) return;
    }
    final resolution = await Navigator.of(context)
        .push<BusinessWorkspaceResolution>(
          MaterialPageRoute(
            builder: (_) => BusinessKycScreen(
              registration: values,
              gstRequired: values['gstin']!.isNotEmpty,
              initialDocuments: _resolution.kycDocuments,
              onViewDocument: widget.onViewDocument,
              initialDetails: {
                ..._resolution.kycDetails,
                // Keep the KYC contact information in sync with any edits made
                // on the preceding business-details form.
                'username':
                    _resolution.kycDetails['username']?.trim().isNotEmpty ==
                        true
                    ? _resolution.kycDetails['username']!
                    : widget.username ?? values['ownerName']!,
                'email': values['businessEmail']!,
                'mobile': values['businessPhone']!,
              },
              onSubmit: (documents, details) =>
                  widget.onSubmit(values, documents, details, _logo),
            ),
          ),
        );
    if (!mounted || resolution == null) return;
    if (widget.editingProfile) {
      Navigator.of(context).pop(resolution);
      return;
    }
    setState(() {
      _resolution = resolution;
      _editing = false;
      _error = null;
    });
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: SubberryColors.canvas,
      appBar: AppBar(
        title: Text(
          widget.editingProfile ? 'Business Profile' : 'Business workspace',
        ),
        actions: [
          if (!widget.editingProfile)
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
        'Business registration incomplete',
        'Complete registration and verification to access your business workspace.',
        Icons.storefront_outlined,
      ),
    };

    return ListView(
      padding: const EdgeInsets.all(24),
      children: [
        const SizedBox(height: 32),
        Icon(icon, size: 44, color: SubberryColors.action),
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
            style: const TextStyle(color: SubberryColors.ink, fontSize: 12),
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
            child: const Text('Continue registration'),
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
    final theme = Theme.of(context);
    return Form(
      key: _formKey,
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(20, 20, 20, 28),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              widget.editingProfile
                  ? 'Edit Details'
                  : _resolution.status == BusinessWorkspaceStatus.rejected
                  ? 'Update business registration'
                  : 'Register your business',
              style: theme.textTheme.titleLarge?.copyWith(
                fontWeight: FontWeight.w700,
              ),
            ),
            if (_resolution.status == BusinessWorkspaceStatus.rejected &&
                _resolution.message != null) ...[
              const SizedBox(height: 8),
              Text(
                _resolution.message!,
                style: const TextStyle(color: SubberryColors.ink, fontSize: 12),
              ),
            ],
            const SizedBox(height: 6),
            Text(
              widget.editingProfile
                  ? 'After you submit your documents and bank details, your workspace will be available again once Subberry approves the changes.'
                  : 'Your business stays unpublished until verification is complete.',
              style: theme.textTheme.bodyMedium?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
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
            _logoPicker(),
            const SizedBox(height: 14),
            _textField(
              controller: _pan,
              label: 'PAN',
              helperText:
                  widget.editingProfile && _resolution.registrationPan == null
                  ? 'You can also enter your PAN during review.'
                  : null,
              validator: (value) {
                if (widget.editingProfile && (value?.trim().isEmpty ?? true)) {
                  return null;
                }
                return isValidBusinessPan(value) ? null : 'Enter a valid PAN.';
              },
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
              controller: _gstin,
              label: 'GSTIN',
              validator: (value) {
                final gstin = value?.trim().toUpperCase() ?? '';
                return gstin.isEmpty ||
                        RegExp(
                          r'^[0-9]{2}[A-Z]{5}[0-9]{4}[A-Z][1-9A-Z]Z[0-9A-Z]$',
                        ).hasMatch(gstin)
                    ? null
                    : 'Enter a valid GSTIN.';
              },
            ),
            if (_error != null) ...[
              const SizedBox(height: 14),
              Text(
                _error!,
                style: const TextStyle(color: SubberryColors.ink, fontSize: 12),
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
                        color: SubberryColors.ink,
                      ),
                    )
                  : const Text('Continue to KYC'),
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
      ),
    );
  }

  String? _required(String? value) =>
      value == null || value.trim().isEmpty ? 'This field is required.' : null;

  // The secure, production registration path saves a draft before the KYC
  // screen. Lightweight test and preview gateways do not persist registrations.
  bool get _logoRequired => !widget.editingProfile && widget.onSaveDetails != null;

  InputDecoration _decoration(String label) => InputDecoration(
    labelText: label,
    labelStyle: const TextStyle(fontSize: 14),
  );

  Widget _textField({
    required TextEditingController controller,
    required String label,
    String? helperText,
    String? Function(String?)? validator,
    int maxLines = 1,
    TextInputType? keyboardType,
  }) => TextFormField(
    controller: controller,
    enabled: !_saving,
    maxLines: maxLines,
    keyboardType: keyboardType,
    validator: validator,
    decoration: _decoration(label).copyWith(helperText: helperText),
  );

  Future<void> _pickLogo() async {
    if (_saving) return;
    setState(() => _logoError = null);
    try {
      final file = await widget.pickLogo();
      if (file == null || !mounted) return;
      final bytes = await file.readAsBytes();
      if (bytes.length > BusinessLogo.maxBytes) {
        throw const FormatException('Logo images must be 2 MB or smaller.');
      }
      if (!mounted) return;
      setState(() => _logo = BusinessLogo(name: file.name, bytes: bytes));
    } on FormatException catch (error) {
      if (mounted) setState(() => _logoError = error.message);
    } on Object {
      if (mounted) {
        setState(() => _logoError = 'Could not read this logo image.');
      }
    }
  }

  Widget _logoPicker() {
    final currentUrl = _field(_resolution.business, 'imageUrl');
    final hasCurrentLogo = currentUrl.isNotEmpty;
    final label = widget.editingProfile
        ? 'Business logo ${hasCurrentLogo ? '(replace optional)' : '(optional)'}'
        : _logoRequired
        ? 'Business logo (required)'
        : 'Business logo';
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(label, style: Theme.of(context).textTheme.labelLarge),
        const SizedBox(height: 6),
        OutlinedButton.icon(
          onPressed: _saving ? null : _pickLogo,
          icon: const Icon(Icons.add_photo_alternate_outlined),
          label: Text(_logo == null ? 'Choose logo image' : 'Change logo image'),
        ),
        if (_logo != null) ...[
          const SizedBox(height: 5),
          Text(
            _logo!.name,
            style: const TextStyle(color: SubberryColors.muted, fontSize: 12),
          ),
        ] else if (hasCurrentLogo) ...[
          const SizedBox(height: 5),
          const Text(
            'Your current logo will be kept.',
            style: TextStyle(color: SubberryColors.muted, fontSize: 12),
          ),
        ],
        if (_logoError != null) ...[
          const SizedBox(height: 5),
          Text(
            _logoError!,
            style: const TextStyle(color: Colors.redAccent, fontSize: 12),
          ),
        ],
      ],
    );
  }
}
