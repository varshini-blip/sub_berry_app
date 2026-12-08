import 'package:material_ui/material_ui.dart';

import '../data/mock_data.dart';
import 'business_module_components.dart';

const registrationBusinessFields = {
  'businessName': 'Business name',
  'category': 'Business category',
  'businessEmail': 'Business email',
  'businessPhone': 'Business mobile number',
  'registeredAddress': 'Registered business address',
  'operatingAddress': 'Operating address',
  'pan': 'PAN',
  'gstin': 'GSTIN (optional)',
};

const registrationOwnerFields = {
  'ownerName': 'Owner / authorised representative',
};

class BusinessRegistrationReview extends StatelessWidget {
  const BusinessRegistrationReview({
    super.key,
    required this.sections,
    required this.canSubmit,
  });

  final List<({String title, List<String> details, VoidCallback edit})>
  sections;
  final bool canSubmit;

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Review Your Details')),
    body: SafeArea(
      child: ListView(
        padding: const EdgeInsets.all(20),
        children: [
          for (final section in sections)
            Card(
              child: Padding(
                padding: const EdgeInsets.all(14),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            section.title,
                            style: Theme.of(context).textTheme.titleMedium,
                          ),
                        ),
                        TextButton(
                          onPressed: section.edit,
                          child: Text(
                            'Edit',
                            semanticsLabel: 'Edit ${section.title}',
                          ),
                        ),
                      ],
                    ),
                    for (final detail in section.details) Text(detail),
                  ],
                ),
              ),
            ),
          const SizedBox(height: 16),
          FilledButton(
            onPressed: canSubmit ? () => Navigator.pop(context, true) : null,
            child: const Text('Submit for verification'),
          ),
        ],
      ),
    ),
  );
}

class RegistrationDetailsEditor extends StatefulWidget {
  const RegistrationDetailsEditor({
    super.key,
    required this.title,
    required this.fields,
    required this.values,
  });

  final String title;
  final Map<String, String> fields;
  final Map<String, String> values;

  @override
  State<RegistrationDetailsEditor> createState() =>
      _RegistrationDetailsEditorState();
}

class _RegistrationDetailsEditorState extends State<RegistrationDetailsEditor> {
  final _form = GlobalKey<FormState>();
  final _changes = <String, String>{};

  String? _validate(String key, String value) {
    if (key == 'gstin' && value.isEmpty) return null;
    if (value.isEmpty) return 'This field is required.';
    final limit = switch (key) {
      'pan' => 10,
      'gstin' => 15,
      'businessEmail' => 254,
      'businessPhone' => 24,
      'registeredAddress' || 'operatingAddress' => 500,
      _ => 120,
    };
    final pattern = switch (key) {
      'pan' => r'^[A-Z]{5}[0-9]{4}[A-Z]$',
      'gstin' => r'^[0-9]{2}[A-Z]{5}[0-9]{4}[A-Z][1-9A-Z]Z[0-9A-Z]$',
      'businessEmail' => r'^[^@\s]+@[^@\s]+\.[^@\s]+$',
      'businessPhone' => r'^[+0-9() -]{7,24}$',
      _ => null,
    };
    return value.length > limit ||
            (pattern != null &&
                !RegExp(pattern, caseSensitive: false).hasMatch(value))
        ? 'Enter a valid value.'
        : null;
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: Text(widget.title)),
    body: SafeArea(
      child: Form(
        key: _form,
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(20),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              for (final field in widget.fields.entries)
                Padding(
                  padding: const EdgeInsets.only(bottom: 12),
                  child: field.key == 'category'
                      ? DropdownButtonFormField<String>(
                          initialValue: widget.values[field.key],
                          isExpanded: true,
                          decoration: businessInputDecoration(field.value),
                          items: [
                            for (final category in businessCategories)
                              DropdownMenuItem(
                                value: category.name,
                                child: Text(category.name),
                              ),
                          ],
                          onChanged: (value) => _changes[field.key] = value!,
                        )
                      : TextFormField(
                          initialValue: widget.values[field.key],
                          decoration: businessInputDecoration(field.value),
                          validator: (value) =>
                              _validate(field.key, (value ?? '').trim()),
                          onSaved: (value) {
                            final text = (value ?? '').trim();
                            _changes[field.key] =
                                field.key == 'pan' || field.key == 'gstin'
                                ? text.toUpperCase()
                                : text;
                          },
                        ),
                ),
              FilledButton(
                onPressed: () {
                  if (!_form.currentState!.validate()) return;
                  _form.currentState!.save();
                  Navigator.pop(context, _changes);
                },
                child: const Text('Done'),
              ),
            ],
          ),
        ),
      ),
    ),
  );
}
