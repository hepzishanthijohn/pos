class LoyaltyOffer {
  final int id;
  final String name;
  final double minAmount;
  final double discount;
  final DateTime startDate;
  final DateTime expiryDate;

  LoyaltyOffer({
    required this.id,
    required this.name,
    required this.minAmount,
    required this.discount,
    required this.startDate,
    required this.expiryDate,
  });

  factory LoyaltyOffer.fromJson(Map<String, dynamic> json) {
    return LoyaltyOffer(
      id: json['id'],
      name: json['name'],
      minAmount: (json['rule_ids'] != null && json['rule_ids'].isNotEmpty)
          ? (json['rule_ids'][0]['minimum_amount']?.toDouble() ?? 0.0)
          : 0.0,
      discount: (json['reward_ids'] != null && json['reward_ids'].isNotEmpty)
          ? (json['reward_ids'][0]['discount']?.toDouble() ?? 0.0)
          : 0.0,
      startDate: DateTime.tryParse(json['date_from'] ?? '') ?? DateTime.now(),
      expiryDate: DateTime.tryParse(json['date_to'] ?? '') ?? DateTime.now(),
    );
  }
}
