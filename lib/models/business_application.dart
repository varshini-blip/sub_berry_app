class BusinessApplication {
  const BusinessApplication({
    required this.businessId,
    required this.name,
    required this.category,
    this.about = '',
    this.contactEmail = '',
    this.phone = '',
    this.address = '',
    this.ownerName = '',
    this.registeredAddress = '',
    this.gstin = '',
    this.imageUrl = '',
    this.createdAt,
    this.registrationRevision,
  });

  final String businessId;
  final String name;
  final String category;
  final String about;
  final String contactEmail;
  final String phone;
  final String address;
  final String ownerName;
  final String registeredAddress;
  final String gstin;
  final String imageUrl;
  final DateTime? createdAt;
  final String? registrationRevision;

  factory BusinessApplication.fromCallableData(Object? value) {
    if (value is! Map) {
      throw const FormatException('A business application was invalid.');
    }
    final data = Map<String, dynamic>.from(value);
    final businessId = data['businessId'];
    final name = data['name'];
    final category = data['category'];
    if (businessId is! String ||
        businessId.trim().isEmpty ||
        name is! String ||
        category is! String) {
      throw const FormatException(
        'A business application was missing its ID, name, or category.',
      );
    }
    final createdAtValue = data['createdAt'];
    final createdAt = createdAtValue is String
        ? DateTime.tryParse(createdAtValue)
        : null;

    return BusinessApplication(
      businessId: businessId,
      name: name,
      category: category,
      about: _optionalString(data, 'about'),
      contactEmail: _optionalString(data, 'contactEmail'),
      phone: _optionalString(data, 'phone'),
      address: _optionalString(data, 'address'),
      ownerName: _optionalString(data, 'ownerName'),
      registeredAddress: _optionalString(data, 'registeredAddress'),
      gstin: _optionalString(data, 'gstin'),
      imageUrl: _optionalString(data, 'imageUrl'),
      createdAt: createdAt,
      registrationRevision: data['registrationRevision'] as String?,
    );
  }

  static String _optionalString(Map<String, dynamic> data, String key) {
    final value = data[key];
    return value is String ? value : '';
  }
}
