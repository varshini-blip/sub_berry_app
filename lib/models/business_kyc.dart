import 'dart:typed_data';

final _businessPanPattern = RegExp(r'^[A-Z]{5}[0-9]{4}[A-Z]$');

bool isValidBusinessPan(String? value) =>
    _businessPanPattern.hasMatch(value?.trim().toUpperCase() ?? '');

enum BusinessKycKind {
  pan('pan', 'PAN'),
  gst('gst', 'GST registration certificate'),
  registration('registration', 'Business registration proof'),
  ownerIdentity('ownerIdentity', 'Owner identity proof');

  const BusinessKycKind(this.key, this.label);

  final String key;
  final String label;
}

class BusinessKycDocument {
  BusinessKycDocument({required this.name, required Uint8List bytes})
    : bytes = bytes.asUnmodifiableView() {
    final extension = name.split('.').last.toLowerCase();
    final signature = switch (extension) {
      'pdf' => const [0x25, 0x50, 0x44, 0x46, 0x2d],
      'jpg' || 'jpeg' => const [0xff, 0xd8, 0xff],
      'png' => const [0x89, 0x50, 0x4e, 0x47, 0x0d, 0x0a, 0x1a, 0x0a],
      _ => const <int>[],
    };
    if (bytes.length > maxBytes) {
      throw const FormatException('Each document must be 4 MB or smaller.');
    }
    if (signature.isEmpty || bytes.length <= signature.length) {
      throw const FormatException('Choose a valid PDF, JPG or PNG file.');
    }
    for (var index = 0; index < signature.length; index++) {
      if (bytes[index] != signature[index]) {
        throw const FormatException('Choose a valid PDF, JPG or PNG file.');
      }
    }
  }

  static const maxBytes = 4 * 1024 * 1024;
  final String name;
  final Uint8List bytes;
}

/// Metadata for a document already stored for a business. File bytes and the
/// storage path are intentionally never exposed to the Flutter client.
class BusinessKycDocumentInfo {
  const BusinessKycDocumentInfo({
    required this.contentType,
    required this.sizeBytes,
  });

  final String contentType;
  final int sizeBytes;

  String get formatLabel => switch (contentType) {
    'application/pdf' => 'PDF',
    'image/jpeg' => 'JPG',
    'image/png' => 'PNG',
    _ => 'File',
  };

  String get sizeLabel {
    if (sizeBytes < 1024) return '$sizeBytes B';
    if (sizeBytes < 1024 * 1024) {
      return '${(sizeBytes / 1024).toStringAsFixed(1)} KB';
    }
    return '${(sizeBytes / (1024 * 1024)).toStringAsFixed(1)} MB';
  }
}
