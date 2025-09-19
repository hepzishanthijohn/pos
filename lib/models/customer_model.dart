// lib/models/customer_model.dart
class Customer {
  final int id;
  final int? remoteId;
  final String name;
  final String? email;
  final String? phone;
  final String contactAddress;
  final Map<String, dynamic> posConfig;
  final String companyType;

  Customer({
    required this.id,
    this.remoteId,
    required this.name,
    required this.posConfig,
    this.email,
    this.phone,
    required this.contactAddress,
    required this.companyType,
  });

  /// Factory constructor to create a Customer from API/DB Map
  factory Customer.fromMap(Map<String, dynamic> map) {
    return Customer(
      id: map['id'] as int,
      remoteId: map['remote_id'] as int?,
      name: map['name'] ?? '',
      email: map['email'] == false ? null : map['email'] as String?,
      phone: map['phone'] == false ? null : map['phone'] as String?,
      contactAddress: map['contact_address'] ?? '',
      companyType: map['company_type'] ?? 'person',
      posConfig: map['posConfig'] is Map<String, dynamic>
          ? map['posConfig'] as Map<String, dynamic>
          : <String, dynamic>{},
    );
  }

  /// Convert a Customer to a Map for database storage
  Map<String, dynamic> toMap() {
    return {
      'id': id,
      'remote_id': remoteId,
      'name': name,
      'email': email,
      'phone': phone,
      'contact_address': contactAddress,
      'company_type': companyType,
      'posConfig': posConfig,
    };
  }
}
