import 'package:flutter/material.dart';

class Expense {
  const Expense({
    this.id,
    required this.date,
    required this.category,
    required this.merchant,
    required this.amount,
    this.payeeVpa,
    this.source = 'manual',
    this.utrRef,
  });

  final String? id;
  final DateTime date;
  final String category;
  final String merchant;
  final double amount;
  final String? payeeVpa;
  final String source;
  final String? utrRef;

  Expense copyWith({
    String? id,
    DateTime? date,
    String? category,
    String? merchant,
    double? amount,
    String? payeeVpa,
    String? source,
    String? utrRef,
  }) {
    return Expense(
      id: id ?? this.id,
      date: date ?? this.date,
      category: category ?? this.category,
      merchant: merchant ?? this.merchant,
      amount: amount ?? this.amount,
      payeeVpa: payeeVpa ?? this.payeeVpa,
      source: source ?? this.source,
      utrRef: utrRef ?? this.utrRef,
    );
  }

  factory Expense.fromJson(Map<String, dynamic> json) {
    final rawDate = json['occurred_at'] as String?;
    return Expense(
      id: json['id'] as String?,
      date: rawDate != null
          ? (DateTime.tryParse(rawDate)?.toLocal() ?? DateTime.now())
          : DateTime.now(),
      category: (json['category'] as String?) ?? 'Other',
      merchant: (json['merchant'] as String?) ?? 'Unknown',
      amount: (json['amount'] as num).toDouble(),
      payeeVpa: json['payee_vpa'] as String?,
      source: (json['source'] as String?) ?? 'manual',
      utrRef: json['utr_ref'] as String?,
    );
  }
}

class CategoryMeta {
  const CategoryMeta(this.name, this.icon, this.color, this.merchants);

  final String name;
  final IconData icon;
  final Color color;
  final List<String> merchants;
}

class ExpenseCategories {
  ExpenseCategories._();

  static const List<CategoryMeta> all = [
    CategoryMeta('Food', Icons.restaurant_rounded, Color(0xFFE2725B),
        ['Swiggy', 'Zomato', 'Restaurant', 'Cafe']),
    CategoryMeta('Subscriptions', Icons.subscriptions_rounded, Color(0xFFEC407A),
        ['Netflix', 'Spotify', 'YouTube']),
    CategoryMeta('Gym', Icons.fitness_center_rounded, Color(0xFF26A69A),
        ['Cult.fit', 'FITPASS', 'Gym']),
    CategoryMeta('Fuel', Icons.local_gas_station_rounded, Color(0xFFF2A65A),
        ['Indian Oil', 'HP', 'Bharat Petroleum']),
    CategoryMeta('Shopping', Icons.shopping_bag_rounded, Color(0xFF9B7EDE),
        ['Amazon', 'Flipkart', 'Myntra']),
    CategoryMeta('Transport', Icons.directions_car_rounded, Color(0xFF4FC3F7),
        ['Uber', 'Ola', 'Metro']),
    CategoryMeta('Bills', Icons.receipt_long_rounded, Color(0xFF66BB6A),
        ['Electricity', 'Mobile', 'Broadband']),
    CategoryMeta('Health', Icons.favorite_rounded, Color(0xFFEF5350),
        ['Pharmacy', 'Clinic']),
  ];

  static const CategoryMeta other =
      CategoryMeta('Other', Icons.category_rounded, Color(0xFF90A4AE), []);

  static CategoryMeta of(String name) {
    for (final c in all) {
      if (c.name == name) return c;
    }
    return other;
  }
}