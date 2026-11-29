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
  const CategoryMeta(
    this.name,
    this.icon,
    this.color,
    this.merchants, {
    this.id,
    this.builtinKey,
    this.iconKey = 'category',
    this.colorHex = '#22D0B4',
    this.countsAsExpense = true,
    this.isCustom = false,
    this.isEdited = false,
  });

  final String? id;
  final String? builtinKey;
  final String name;
  final String iconKey;
  final String colorHex;
  final IconData icon;
  final Color color;
  final List<String> merchants;
  final bool countsAsExpense;
  final bool isCustom;
  final bool isEdited;

  factory CategoryMeta.fromJson(Map<String, dynamic> json) {
    final name = (json['name'] as String?) ?? 'Other';
    final iconKey = (json['icon_key'] as String?) ?? 'category';
    final colorHex = (json['color_hex'] as String?) ?? '#22D0B4';
    return CategoryMeta(
      name,
      ExpenseCategories.iconFromKey(iconKey),
      ExpenseCategories.colorFromHex(colorHex),
      const [],
      id: json['id'] as String?,
      builtinKey: json['builtin_key'] as String?,
      iconKey: iconKey,
      colorHex: colorHex,
      countsAsExpense: (json['counts_as_expense'] as bool?) ?? true,
      isCustom: (json['is_custom'] as bool?) ?? false,
      isEdited: (json['is_edited'] as bool?) ?? false,
    );
  }
}

class ExpenseCategories {
  ExpenseCategories._();

  static const Map<String, IconData> iconChoices = {
    'restaurant': Icons.restaurant_rounded,
    'movie': Icons.movie_outlined,
    'laundry': Icons.local_laundry_service_outlined,
    'subscriptions': Icons.subscriptions_rounded,
    'fitness': Icons.fitness_center_rounded,
    'fuel': Icons.local_gas_station_rounded,
    'shopping': Icons.shopping_bag_rounded,
    'car': Icons.directions_car_rounded,
    'receipt': Icons.receipt_long_rounded,
    'favorite': Icons.favorite_rounded,
    'family': Icons.people_alt_outlined,
    'home': Icons.home_outlined,
    'school': Icons.school_outlined,
    'pets': Icons.pets_outlined,
    'gift': Icons.card_giftcard_rounded,
    'category': Icons.category_rounded,
  };

  static const List<String> colorHexChoices = [
    '#22D0B4',
    '#4FC3F7',
    '#FFD54F',
    '#FF7043',
    '#9B7EDE',
    '#EC407A',
    '#66BB6A',
    '#26A69A',
  ];

  static IconData iconFromKey(String key) =>
      iconChoices[key] ?? Icons.category_rounded;

  static Color colorFromHex(String hex) {
    final clean = hex.replaceFirst('#', '').trim();
    if (clean.length == 6) {
      final val = int.tryParse('FF$clean', radix: 16);
      if (val != null) return Color(val);
    }
    return const Color(0xFF22D0B4);
  }

  static const List<CategoryMeta> _defaultBuiltIn = [
    CategoryMeta(
      'Food',
      Icons.restaurant_rounded,
      Color(0xFFE2725B),
      ['Swiggy', 'Zomato', 'Restaurant', 'Cafe'],
      builtinKey: 'Food',
      iconKey: 'restaurant',
      colorHex: '#E2725B',
    ),
    CategoryMeta(
      'Entertainment',
      Icons.movie_outlined,
      Color(0xFFFF7043),
      ['BookMyShow', 'PVR', 'INOX'],
      builtinKey: 'Entertainment',
      iconKey: 'movie',
      colorHex: '#FF7043',
    ),
    CategoryMeta(
      'Laundry',
      Icons.local_laundry_service_outlined,
      Color(0xFF29B6F6),
      ['UClean', 'Tumbledry', 'Dry Clean'],
      builtinKey: 'Laundry',
      iconKey: 'laundry',
      colorHex: '#29B6F6',
    ),
    CategoryMeta(
      'Subscriptions',
      Icons.subscriptions_rounded,
      Color(0xFFEC407A),
      ['Netflix', 'Spotify', 'YouTube'],
      builtinKey: 'Subscriptions',
      iconKey: 'subscriptions',
      colorHex: '#EC407A',
    ),
    CategoryMeta(
      'Gym',
      Icons.fitness_center_rounded,
      Color(0xFF26A69A),
      ['Cult.fit', 'FITPASS', 'Gym'],
      builtinKey: 'Gym',
      iconKey: 'fitness',
      colorHex: '#26A69A',
    ),
    CategoryMeta(
      'Fuel',
      Icons.local_gas_station_rounded,
      Color(0xFFF2A65A),
      ['Indian Oil', 'HP', 'Bharat Petroleum'],
      builtinKey: 'Fuel',
      iconKey: 'fuel',
      colorHex: '#F2A65A',
    ),
    CategoryMeta(
      'Shopping',
      Icons.shopping_bag_rounded,
      Color(0xFF9B7EDE),
      ['Amazon', 'Flipkart', 'Myntra'],
      builtinKey: 'Shopping',
      iconKey: 'shopping',
      colorHex: '#9B7EDE',
    ),
    CategoryMeta(
      'Transport',
      Icons.directions_car_rounded,
      Color(0xFF4FC3F7),
      ['Uber', 'Ola', 'Metro'],
      builtinKey: 'Transport',
      iconKey: 'car',
      colorHex: '#4FC3F7',
    ),
    CategoryMeta(
      'Bills',
      Icons.receipt_long_rounded,
      Color(0xFF66BB6A),
      ['Electricity', 'Mobile', 'Broadband'],
      builtinKey: 'Bills',
      iconKey: 'receipt',
      colorHex: '#66BB6A',
    ),
    CategoryMeta(
      'Health',
      Icons.favorite_rounded,
      Color(0xFFEF5350),
      ['Pharmacy', 'Clinic'],
      builtinKey: 'Health',
      iconKey: 'favorite',
      colorHex: '#EF5350',
    ),
    CategoryMeta(
      'Friends & Family',
      Icons.people_alt_outlined,
      Color(0xFFFFD54F),
      ['Family', 'Friends', 'Transfer'],
      builtinKey: 'Friends & Family',
      iconKey: 'family',
      colorHex: '#FFD54F',
      countsAsExpense: false,
    ),
  ];

  static const CategoryMeta _defaultOther = CategoryMeta(
    'Other',
    Icons.category_rounded,
    Color(0xFF90A4AE),
    [],
    builtinKey: 'Other',
    iconKey: 'category',
    colorHex: '#90A4AE',
  );

  static List<CategoryMeta> _builtIn = List.of(_defaultBuiltIn);
  static CategoryMeta _other = _defaultOther;
  static List<CategoryMeta> _custom = [];

  static List<CategoryMeta> get builtIn => List.unmodifiable(_builtIn);
  static CategoryMeta get other => _other;
  static List<CategoryMeta> get custom => List.unmodifiable(_custom);

  static List<CategoryMeta> get all => [..._builtIn, ..._custom];

  static List<CategoryMeta> get allWithOther => [..._builtIn, ..._custom, _other];

  static void setCategoriesFromServer(List<CategoryMeta> items) {
    final nextBuiltIn = <CategoryMeta>[];
    final nextCustom = <CategoryMeta>[];
    CategoryMeta nextOther = _defaultOther;

    for (final item in items) {
      if (item.isCustom) {
        nextCustom.add(item);
      } else if (item.builtinKey == 'Other') {
        nextOther = item;
      } else {
        nextBuiltIn.add(item);
      }
    }

    if (nextBuiltIn.isNotEmpty) {
      _builtIn = nextBuiltIn;
    }
    _other = nextOther;
    _custom = nextCustom;
  }

  static void setCustomCategories(List<CategoryMeta> list) {
    _custom = list;
  }

  static CategoryMeta of(String name) {
    for (final c in _builtIn) {
      if (c.name == name) return c;
    }
    for (final c in _custom) {
      if (c.name == name) return c;
    }
    if (_other.name == name) return _other;
    return _other;
  }

  static bool countsAsExpense(String name) => of(name).countsAsExpense;
}
