import 'package:material_ui/material_ui.dart';

import '../design/subberry_theme.dart';

class BusinessAccountScreen extends StatefulWidget {
  const BusinessAccountScreen({
    super.key,
    required this.roleLabel,
    required this.onSignOut,
    this.name,
    this.email,
    this.phoneNumber,
    this.businessId,
  });

  final String roleLabel;
  final Future<void> Function() onSignOut;
  final String? name;
  final String? email;
  final String? phoneNumber;
  final String? businessId;

  @override
  State<BusinessAccountScreen> createState() => _BusinessAccountScreenState();
}

class _BusinessAccountScreenState extends State<BusinessAccountScreen> {
  bool _signingOut = false;

  Future<void> _confirmSignOut() async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Sign out?'),
        content: const Text('Are you sure you want to sign out?'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Sign out'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    setState(() => _signingOut = true);
    try {
      await widget.onSignOut();
    } on Object catch (error, stackTrace) {
      FlutterError.reportError(
        FlutterErrorDetails(
          exception: error,
          stack: stackTrace,
          library: 'Subberry business sign out',
        ),
      );
      if (!mounted) return;
      setState(() => _signingOut = false);
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Sign out failed. Please try again.')),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Profile')),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(20, 12, 20, 32),
        children: [
          Center(
            child: Column(
              children: [
                const CircleAvatar(
                  radius: 34,
                  backgroundColor: SubberryColors.selection,
                  child: Icon(
                    Icons.person_rounded,
                    size: 36,
                    color: SubberryColors.action,
                  ),
                ),
                const SizedBox(height: 12),
                Text(
                  _displayValue(widget.name),
                  style: Theme.of(context).textTheme.titleLarge,
                  textAlign: TextAlign.center,
                ),
                const SizedBox(height: 4),
                Text(
                  widget.roleLabel,
                  style: Theme.of(context).textTheme.bodyMedium
                      ?.copyWith(color: SubberryColors.muted),
                ),
              ],
            ),
          ),
          const SizedBox(height: 28),
          Text('Basic details', style: Theme.of(context).textTheme.titleMedium),
          const SizedBox(height: 12),
          _detailsCard([
            _detail('Name', widget.name),
            _detail('Email', widget.email),
            _detail('Phone number', widget.phoneNumber),
            _detail('Business ID', widget.businessId),
          ]),
          const SizedBox(height: 24),
          FilledButton.icon(
            onPressed: _signingOut ? null : _confirmSignOut,
            icon: const Icon(Icons.logout_rounded),
            label: Text(_signingOut ? 'Signing out…' : 'Sign out'),
          ),
        ],
      ),
    );
  }

  Widget _detailsCard(List<Widget> details) => Container(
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

  Widget _detail(String label, String? value) {
    final text = _displayValue(value);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            label,
            style: Theme.of(context).textTheme.labelMedium
                ?.copyWith(color: SubberryColors.muted),
          ),
          const SizedBox(height: 3),
          Text(text, style: Theme.of(context).textTheme.bodyLarge),
        ],
      ),
    );
  }

  String _displayValue(String? value) {
    final trimmed = value?.trim();
    return trimmed == null || trimmed.isEmpty ? '—' : trimmed;
  }
}
