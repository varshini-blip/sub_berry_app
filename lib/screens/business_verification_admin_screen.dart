import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../design/subberry_theme.dart';
import '../models/business_application.dart';

typedef BusinessApplicationsLoader =
    Future<List<BusinessApplication>> Function();
typedef BusinessApplicationReviewer = Future<void> Function(
  BusinessApplication application,
  String decision,
  String? reason,
);

class BusinessVerificationAdminScreen extends StatefulWidget {
  const BusinessVerificationAdminScreen({
    super.key,
    required this.loadApplications,
    required this.reviewApplication,
    required this.onSignOut,
  });

  final BusinessApplicationsLoader loadApplications;
  final BusinessApplicationReviewer reviewApplication;
  final VoidCallback onSignOut;

  @override
  State<BusinessVerificationAdminScreen> createState() =>
      _BusinessVerificationAdminScreenState();
}

class _BusinessVerificationAdminScreenState
    extends State<BusinessVerificationAdminScreen> {
  List<BusinessApplication> _applications = const [];
  String? _error;
  String? _workingBusinessId;
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    unawaited(_loadApplications());
  }

  Future<void> _loadApplications() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final applications = await widget.loadApplications();
      if (!mounted) return;
      setState(() {
        _applications = applications;
        _loading = false;
      });
    } on Object catch (error, stackTrace) {
      FlutterError.reportError(
        FlutterErrorDetails(
          exception: error,
          stack: stackTrace,
          library: 'Subberry business application review',
        ),
      );
      if (!mounted) return;
      setState(() {
        _error = error.toString();
        _loading = false;
      });
    }
  }

  Future<String?> _rejectionReason() async {
    final controller = TextEditingController();
    final reason = await showDialog<String>(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, setDialogState) => AlertDialog(
          title: const Text('Request more information'),
          content: TextField(
            controller: controller,
            autofocus: true,
            maxLines: 3,
            maxLength: 1000,
            decoration: const InputDecoration(
              labelText: 'Reason',
              hintText: 'Explain what needs to be corrected.',
            ),
            onChanged: (_) => setDialogState(() {}),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: controller.text.trim().isEmpty
                  ? null
                  : () => Navigator.pop(context, controller.text.trim()),
              child: const Text('Submit'),
            ),
          ],
        ),
      ),
    );
    controller.dispose();
    return reason;
  }

  Future<void> _review(BusinessApplication application, String decision) async {
    final confirmed = decision == 'approved'
        ? await _confirmApproval(application)
        : true;
    if (!mounted || !confirmed) return;
    final reason = decision == 'rejected' ? await _rejectionReason() : null;
    if (!mounted || (decision == 'rejected' && reason == null)) return;
    setState(() {
      _workingBusinessId = application.businessId;
      _error = null;
    });
    try {
      await widget.reviewApplication(application, decision, reason);
      if (!mounted) return;
      setState(() {
        _applications = _applications
            .where((item) => item.businessId != application.businessId)
            .toList();
        _workingBusinessId = null;
      });
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            decision == 'approved'
                ? application.registrationRevision != null
                      ? 'Profile update approved. Access restored for ${application.name}.'
                      : '${application.name} approved for publication.'
                : 'Changes requested for ${application.name}.',
          ),
        ),
      );
    } on Object catch (error, stackTrace) {
      FlutterError.reportError(
        FlutterErrorDetails(
          exception: error,
          stack: stackTrace,
          library: 'Subberry business application review',
        ),
      );
      if (!mounted) return;
      setState(() {
        _error = error.toString();
        _workingBusinessId = null;
      });
    }
  }

  Future<bool> _confirmApproval(BusinessApplication application) async {
    final isProfileUpdate = application.registrationRevision != null;
    return await showDialog<bool>(
          context: context,
          builder: (context) => AlertDialog(
            title: Text(
              isProfileUpdate
                  ? 'Approve this profile update?'
                  : 'Approve this business?',
            ),
            content: Text(
              isProfileUpdate
                  ? 'This will publish the updated details for ${application.name} and restore workspace access for its verified owner.'
                  : 'This will publish ${application.name} and allow its verified owner to access the business dashboard.',
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(context, false),
                child: const Text('Cancel'),
              ),
              FilledButton(
                onPressed: () => Navigator.pop(context, true),
                child: Text(
                  isProfileUpdate
                      ? 'Approve and restore access'
                      : 'Approve and publish',
                ),
              ),
            ],
          ),
        ) ??
        false;
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: SubberryColors.canvas,
      appBar: AppBar(
        title: const Text('Business verification'),
        actions: [
          IconButton(
            tooltip: 'Refresh applications',
            onPressed: _loading ? null : _loadApplications,
            icon: const Icon(Icons.refresh_rounded),
          ),
          TextButton(
            onPressed: widget.onSignOut,
            child: const Text('Sign out'),
          ),
        ],
      ),
      body: SafeArea(
        child: _loading && _applications.isEmpty
            ? const Center(
                child: CircularProgressIndicator(color: SubberryColors.action),
              )
            : RefreshIndicator(
                onRefresh: _loadApplications,
                child: ListView(
                  physics: const AlwaysScrollableScrollPhysics(),
                  padding: const EdgeInsets.all(20),
                  children: [
                    Text(
                      'Pending business applications',
                      style: Theme.of(context).textTheme.headlineSmall,
                    ),
                    const SizedBox(height: 8),
                    const Text(
                      'Review the submitted business details before approving publication.',
                      style: TextStyle(
                        color: SubberryColors.muted,
                        fontSize: 13,
                      ),
                    ),
                    if (_error != null) ...[
                      const SizedBox(height: 16),
                      _errorPanel(),
                    ],
                    if (_loading && _applications.isNotEmpty) ...[
                      const SizedBox(height: 12),
                      const LinearProgressIndicator(),
                    ],
                    if (!_loading && _applications.isEmpty) ...[
                      const SizedBox(height: 28),
                      const Text(
                        'There are no business applications awaiting review.',
                        textAlign: TextAlign.center,
                        style: TextStyle(color: SubberryColors.muted),
                      ),
                    ],
                    for (final application in _applications)
                      _applicationCard(application),
                  ],
                ),
              ),
      ),
    );
  }

  Widget _errorPanel() => Container(
    padding: const EdgeInsets.all(14),
    decoration: BoxDecoration(
      color: SubberryColors.surface,
      borderRadius: BorderRadius.circular(14),
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(_error!, style: const TextStyle(color: SubberryColors.ink)),
        TextButton(
          onPressed: _loading ? null : _loadApplications,
          child: const Text('Retry'),
        ),
      ],
    ),
  );

  Widget _applicationCard(BusinessApplication application) {
    final isWorking = _workingBusinessId == application.businessId;
    final actionsEnabled = _workingBusinessId == null;
    return Card(
      margin: const EdgeInsets.only(top: 18),
      color: SubberryColors.paper,
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                _BusinessLogo(imageUrl: application.imageUrl),
                const SizedBox(width: 12),
                Expanded(
                  child: Text(
                    application.name,
                    style: const TextStyle(
                      color: SubberryColors.ink,
                      fontSize: 18,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 4),
            Text(
              application.category,
              style: const TextStyle(
                color: SubberryColors.action,
                fontWeight: FontWeight.w600,
              ),
            ),
            if (application.about.isNotEmpty) ...[
              const SizedBox(height: 10),
              Text(application.about),
            ],
            const SizedBox(height: 10),
            if (application.registrationRevision != null)
              _detail('Application type', 'Profile update'),
            _detail('Owner', application.ownerName),
            _detail('Business email', application.contactEmail),
            _detail('Phone', application.phone),
            _detail('Operating address', application.address),
            _detail('Registered address', application.registeredAddress),
            _detail('GSTIN', application.gstin),
            if (application.createdAt case final createdAt?) ...[
              _detail('Submitted', _formatDate(createdAt)),
            ],
            const SizedBox(height: 14),
            Row(
              children: [
                Expanded(
                  child: FilledButton(
                    onPressed: isWorking
                        ? null
                        : actionsEnabled
                        ? () => _review(application, 'approved')
                        : null,
                    child: isWorking
                        ? const SizedBox(
                            width: 18,
                            height: 18,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                        : const Text('Approve'),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: OutlinedButton(
                    onPressed: isWorking
                        ? null
                        : actionsEnabled
                        ? () => _review(application, 'rejected')
                        : null,
                    child: const Text('Request changes'),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _detail(String label, String value) {
    if (value.trim().isEmpty) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(top: 4),
      child: Text(
        '$label: $value',
        style: const TextStyle(color: SubberryColors.muted, fontSize: 12),
      ),
    );
  }

  String _formatDate(DateTime value) {
    final date = value.toLocal();
    final month = date.month.toString().padLeft(2, '0');
    final day = date.day.toString().padLeft(2, '0');
    return '${date.year}-$month-$day';
  }
}

class _BusinessLogo extends StatelessWidget {
  const _BusinessLogo({required this.imageUrl});

  final String imageUrl;

  @override
  Widget build(BuildContext context) => ClipRRect(
    borderRadius: BorderRadius.circular(10),
    child: SizedBox(
      width: 48,
      height: 48,
      child: imageUrl.trim().isEmpty
          ? const ColoredBox(
              color: SubberryColors.surface,
              child: Icon(Icons.storefront_outlined, color: SubberryColors.action),
            )
          : Image.network(
              imageUrl,
              fit: BoxFit.cover,
              errorBuilder: (_, _, _) => const ColoredBox(
                color: SubberryColors.surface,
                child: Icon(Icons.storefront_outlined, color: SubberryColors.action),
              ),
            ),
    ),
  );
}
