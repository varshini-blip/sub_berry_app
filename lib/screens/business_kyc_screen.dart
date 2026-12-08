import 'package:file_selector/file_selector.dart';
import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

import '../design/subberry_theme.dart';
import '../models/business_access.dart';
import '../models/business_kyc.dart';
import '../services/auth_service.dart';
import 'business_registration_review.dart';

class BusinessKycScreen extends StatefulWidget {
  const BusinessKycScreen({
    super.key,
    required this.gstRequired,
    required this.onSubmit,
    this.initialDetails = const {},
    this.initialDocuments = const {},
    this.onViewDocument,
    this.registration,
    this.pickFile = _pickKycFile,
  });

  final bool gstRequired;
  final Map<String, String> initialDetails;
  final Map<BusinessKycKind, BusinessKycDocumentInfo> initialDocuments;
  final Future<Uri> Function(BusinessKycKind kind)? onViewDocument;
  final Map<String, String>? registration;
  final Future<BusinessWorkspaceResolution> Function(
    Map<BusinessKycKind, BusinessKycDocument> documents,
    Map<String, String> details,
  )
  onSubmit;
  final Future<XFile?> Function() pickFile;

  @override
  State<BusinessKycScreen> createState() => _BusinessKycScreenState();
}

Future<XFile?> _pickKycFile() => openFile(
  acceptedTypeGroups: const [
    XTypeGroup(
      label: 'KYC documents',
      extensions: ['pdf', 'jpg', 'jpeg', 'png'],
      mimeTypes: ['application/pdf', 'image/jpeg', 'image/png'],
      uniformTypeIdentifiers: ['com.adobe.pdf', 'public.jpeg', 'public.png'],
    ),
  ],
);

class _BusinessKycScreenState extends State<BusinessKycScreen> {
  static const _contactFields = {
    'username': 'Username',
    'email': 'Email',
    'mobile': 'Mobile number',
  };
  static const _addressFields = {
    'line1': 'Address line 1',
    'line2': 'Address line 2 (optional)',
    'city': 'City',
    'state': 'State',
    'pincode': 'PIN code',
  };
  static const _bankFields = {
    'bankName': 'Bank name',
    'accountNumber': 'Bank account number',
    'ifsc': 'IFSC',
    'merchantId': 'Merchant ID',
    'upiId': 'UPI ID (optional)',
  };
  final _detailsForm = GlobalKey<FormState>();
  final _documentsSection = GlobalKey();
  final _bankSection = GlobalKey();
  late final _details = {
    for (final key in [
      ..._contactFields.keys,
      ..._addressFields.keys,
      ..._bankFields.keys,
    ])
      key: TextEditingController(text: widget.initialDetails[key]),
  };
  final _documents = <BusinessKycKind, BusinessKycDocument>{};
  final _errors = <BusinessKycKind, String>{};
  bool _picking = false;
  bool _reviewing = false;
  bool _submitting = false;
  bool _viewing = false;
  String? _submitError;

  @override
  void dispose() {
    for (final controller in _details.values) {
      controller.dispose();
    }
    super.dispose();
  }

  String? _validateDetail(String key, String? input) {
    final value = input?.trim() ?? '';
    if (value.isEmpty) {
      return key == 'line2' || key == 'upiId'
          ? null
          : 'This field is required.';
    }
    final pattern = switch (key) {
      'email' => r'^[^@\s]+@[^@\s]+\.[^@\s]+$',
      'mobile' => r'^(?:\+?91)?[6-9][0-9]{9}$',
      'pincode' => r'^[1-9][0-9]{5}$',
      'accountNumber' => r'^[0-9]{1,34}$',
      'ifsc' => r'^[A-Z]{4}0[A-Z0-9]{6}$',
      'upiId' => r'^[A-Za-z0-9._-]+@[A-Za-z0-9.-]+$',
      _ => null,
    };
    final normalized = key == 'mobile'
        ? value.replaceAll(RegExp(r'[\s()-]'), '')
        : value;
    if (value.length > 254 ||
        (pattern != null &&
            !RegExp(pattern, caseSensitive: false).hasMatch(normalized))) {
      return 'Enter a valid value.';
    }
    return null;
  }

  Widget _detailField(MapEntry<String, String> field) => Padding(
    padding: const EdgeInsets.only(bottom: 12),
    child: TextFormField(
      controller: _details[field.key],
      enabled: !_submitting,
      decoration: InputDecoration(
        labelText: field.value,
        contentPadding: const EdgeInsets.symmetric(
          horizontal: 14,
          vertical: 14,
        ),
      ),
      textCapitalization: field.key == 'ifsc'
          ? TextCapitalization.characters
          : TextCapitalization.none,
      keyboardType: switch (field.key) {
        'email' || 'upiId' => TextInputType.emailAddress,
        'mobile' => TextInputType.phone,
        'accountNumber' || 'pincode' => TextInputType.number,
        _ => TextInputType.text,
      },
      validator: (value) => _validateDetail(field.key, value),
    ),
  );

  bool _required(BusinessKycKind kind) =>
      kind != BusinessKycKind.gst ||
      (widget.registration?['gstin']?.isNotEmpty ?? widget.gstRequired);

  Future<void> _pick(BusinessKycKind kind) async {
    setState(() => _picking = true);
    try {
      final file = await widget.pickFile();
      if (file == null || !mounted) return;
      if (await file.length() > BusinessKycDocument.maxBytes) {
        throw const FormatException('Each document must be 4 MB or smaller.');
      }
      final document = BusinessKycDocument(
        name: file.name,
        bytes: await file.readAsBytes(),
      );
      if (!mounted) return;
      setState(() {
        _documents[kind] = document;
        _errors.remove(kind);
        _submitError = null;
      });
    } on FormatException catch (error) {
      if (mounted) setState(() => _errors[kind] = error.message);
    } on Object {
      if (mounted) setState(() => _errors[kind] = 'Could not read this file.');
    } finally {
      if (mounted) setState(() => _picking = false);
    }
  }

  Future<void> _view(BusinessKycKind kind) async {
    final viewDocument = widget.onViewDocument;
    if (_viewing || viewDocument == null) return;
    setState(() => _viewing = true);
    try {
      final uri = await viewDocument(kind);
      if (!await launchUrl(uri, mode: LaunchMode.externalApplication)) {
        throw const FormatException('Could not open the submitted document.');
      }
    } on Object catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            error is AuthServiceException
                ? error.message
                : 'Could not open the submitted document. Please try again.',
          ),
        ),
      );
    } finally {
      if (mounted) setState(() => _viewing = false);
    }
  }

  bool _validate() {
    final detailsValid = _detailsForm.currentState?.validate() ?? false;
    final missing = BusinessKycKind.values.where(
      (kind) => _required(kind) && !_documents.containsKey(kind),
    );
    if (missing.isNotEmpty) {
      setState(() {
        for (final kind in missing) {
          _errors[kind] = 'Choose a document to continue.';
        }
      });
      return false;
    }
    if (!detailsValid) {
      setState(() => _submitError = 'Check the highlighted KYC details.');
      return false;
    }
    return true;
  }

  Future<void> _review() async {
    if (_reviewing || !_validate()) return;
    final registration = widget.registration;
    if (registration == null) {
      await _submit();
      return;
    }
    FocusScope.of(context).unfocus();
    setState(() => _reviewing = true);
    GlobalKey? editSection;
    final submitted = await Navigator.of(context).push<bool>(
      MaterialPageRoute(
        builder: (routeContext) => StatefulBuilder(
          builder: (context, refresh) {
            Future<void> editFields(
              String title,
              Map<String, String> fields,
            ) async {
              final changes = await Navigator.of(context)
                  .push<Map<String, String>>(
                    MaterialPageRoute(
                      builder: (_) => RegistrationDetailsEditor(
                        title: title,
                        fields: fields,
                        values: registration,
                      ),
                    ),
                  );
              if (changes == null || !context.mounted) return;
              refresh(() => registration.addAll(changes));
            }

            void editKycSection(GlobalKey section) {
              editSection = section;
              Navigator.pop(routeContext, false);
            }

            final hasValidPan = isValidBusinessPan(registration['pan']);
            return BusinessRegistrationReview(
              canSubmit:
                  hasValidPan &&
                  BusinessKycKind.values.every(
                    (kind) => !_required(kind) || _documents.containsKey(kind),
                  ),
              sections: [
                (
                  title: 'Business Information',
                  details: [
                    'Business ID: ${registration['businessRegistrationId']}',
                    if (!hasValidPan) 'Edit Business Information to enter your PAN before submitting.',
                    for (final field in registrationBusinessFields.entries)
                      if (registration[field.key]?.isNotEmpty == true)
                        '${field.value}: ${field.key == 'pan' ? _mask(registration[field.key]!) : registration[field.key]}',
                  ],
                  edit: () => editFields(
                    'Business Information',
                    registrationBusinessFields,
                  ),
                ),
                (
                  title: 'Owner Information',
                  details: [registration['ownerName'] ?? ''],
                  edit: () =>
                      editFields('Owner Information', registrationOwnerFields),
                ),
                (
                  title: 'KYC Documents',
                  details: [
                    for (final kind in BusinessKycKind.values)
                      '${kind.label}: ${_documents[kind]?.name ?? (_required(kind) ? 'Required' : 'Not provided')}',
                    for (final field in {
                      ..._contactFields,
                      ..._addressFields,
                    }.entries)
                      if (_details[field.key]!.text.trim().isNotEmpty)
                        '${field.value}: ${_details[field.key]!.text.trim()}',
                  ],
                  edit: () => editKycSection(_documentsSection),
                ),
                (
                  title: 'Bank Details',
                  details: [
                    for (final field in _bankFields.entries)
                      if (_details[field.key]!.text.trim().isNotEmpty)
                        '${field.value}: ${field.key == 'accountNumber' ? _mask(_details[field.key]!.text.trim()) : _details[field.key]!.text.trim()}',
                  ],
                  edit: () => editKycSection(_bankSection),
                ),
              ],
            );
          },
        ),
      ),
    );
    if (!mounted) return;
    setState(() => _reviewing = false);
    if (submitted == true && _validate()) {
      await _submit();
    } else {
      final sectionContext = editSection?.currentContext;
      if (sectionContext != null && sectionContext.mounted) {
        await Scrollable.ensureVisible(sectionContext);
      }
    }
  }

  String _mask(String value) =>
      value.length <= 4 ? '••••' : '••••${value.substring(value.length - 4)}';

  Future<void> _submit() async {
    setState(() {
      _submitting = true;
      _submitError = null;
    });
    try {
      final result = await widget.onSubmit(Map.unmodifiable(_documents), {
        for (final entry in _details.entries)
          entry.key: entry.value.text.trim(),
      });
      if (mounted) {
        setState(() => _submitting = false);
        Navigator.of(context).pop(result);
      }
    } on Object catch (error) {
      if (!mounted) return;
      setState(() {
        _submitting = false;
        _submitError = error is AuthServiceException
            ? error.message
            : 'Could not submit your documents. Please try again.';
      });
    }
  }

  Widget _documentRow(BuildContext context, BusinessKycKind kind) {
    final theme = Theme.of(context);
    final document = _documents[kind];
    final existingDocument = widget.initialDocuments[kind];
    final disabled = _picking || _submitting || _viewing;
    return Card(
      margin: const EdgeInsets.only(bottom: 8),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(12, 6, 8, 6),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        _required(kind)
                            ? kind.label
                            : '${kind.label} (optional)',
                        style: theme.textTheme.titleSmall,
                      ),
                      if (document != null)
                        Text(
                          document.name,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: theme.textTheme.bodySmall,
                        ),
                      if (document == null && existingDocument != null)
                        Text(
                          'Previously submitted · ${existingDocument.formatLabel} · ${existingDocument.sizeLabel}',
                          style: theme.textTheme.bodySmall,
                        ),
                    ],
                  ),
                ),
                if (existingDocument != null && widget.onViewDocument != null)
                  TextButton(
                    onPressed: disabled ? null : () => _view(kind),
                    child: const Text('View'),
                  ),
                TextButton(
                  onPressed: disabled ? null : () => _pick(kind),
                  child: Text(
                    document != null || existingDocument != null
                        ? 'Replace file'
                        : 'Choose file',
                  ),
                ),
              ],
            ),
            if (_errors[kind] case final error?)
              Padding(
                padding: const EdgeInsets.only(bottom: 6),
                child: Text(
                  error,
                  style: TextStyle(color: theme.colorScheme.error),
                ),
              ),
            if (!_required(kind) && document != null)
              TextButton(
                onPressed: disabled
                    ? null
                    : () => setState(() {
                        _documents.remove(kind);
                        _errors.remove(kind);
                      }),
                child: const Text('Remove file'),
              ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) => PopScope(
    canPop: !_submitting,
    child: Scaffold(
      backgroundColor: SubberryColors.canvas,
      appBar: AppBar(title: const Text('KYC Verification')),
      body: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(20, 16, 20, 24),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                'Upload your documents',
                key: _documentsSection,
                style: Theme.of(context).textTheme.titleLarge,
              ),
              const SizedBox(height: 8),
              const Text('Use PDF, JPG or PNG files up to 4 MB each.'),
              const SizedBox(height: 18),
              for (final kind in BusinessKycKind.values)
                _documentRow(context, kind),
              const SizedBox(height: 12),
              Form(
                key: _detailsForm,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    for (final section in {
                      'Contact details': _contactFields,
                      'Address': _addressFields,
                      'Bank details': _bankFields,
                    }.entries) ...[
                      const SizedBox(height: 8),
                      Text(
                        section.key,
                        key: section.key == 'Bank details'
                            ? _bankSection
                            : null,
                        style: Theme.of(context).textTheme.titleLarge,
                      ),
                      const SizedBox(height: 12),
                      ...section.value.entries.map(_detailField),
                    ],
                  ],
                ),
              ),
              const SizedBox(height: 12),
              if (_submitError case final error?)
                Text(
                  error,
                  style: TextStyle(color: Theme.of(context).colorScheme.error),
                ),
              const SizedBox(height: 12),
              FilledButton(
                onPressed: _picking || _submitting || _reviewing
                    ? null
                    : _review,
                child: _submitting
                    ? const Text('Uploading documents…')
                    : Text(
                        widget.registration == null
                            ? 'Submit for verification'
                            : 'Review your details',
                      ),
              ),
            ],
          ),
        ),
      ),
    ),
  );
}
