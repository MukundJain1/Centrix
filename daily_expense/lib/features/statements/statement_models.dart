class StatementRowPreview {
  StatementRowPreview({
    required this.rowIndex,
    required this.occurredDate,
    required this.amount,
    required this.merchant,
    required this.payeeVpa,
    required this.utrRef,
    required this.txType,
    required this.suggestedCategory,
    required this.isDuplicate,
    required this.rawNarration,
    required this.selected,
    required this.category,
    this.rememberCategory = false,
  });

  final int rowIndex;
  final String occurredDate; // YYYY-MM-DD
  final double amount;
  final String merchant;
  final String? payeeVpa;
  final String? utrRef;
  String txType; // 'expense' | 'income' | 'moved'
  final String suggestedCategory;
  final bool isDuplicate;
  final String rawNarration;

  bool selected;
  String category;
  bool rememberCategory;

  factory StatementRowPreview.fromJson(Map<String, dynamic> json) {
    final isDup = (json['is_duplicate'] as bool?) ?? false;
    final cat = (json['suggested_category'] as String?) ?? 'Other';
    return StatementRowPreview(
      rowIndex: (json['row_index'] as num?)?.toInt() ?? 0,
      occurredDate: (json['occurred_date'] as String?) ?? '',
      amount: (json['amount'] as num).toDouble(),
      merchant: (json['merchant'] as String?) ?? 'Bank Entry',
      payeeVpa: json['payee_vpa'] as String?,
      utrRef: json['utr_ref'] as String?,
      txType: (json['tx_type'] as String?) ?? 'expense',
      suggestedCategory: cat,
      isDuplicate: isDup,
      rawNarration: (json['raw_narration'] as String?) ?? '',
      selected: !isDup,
      category: cat,
    );
  }

  Map<String, dynamic> toConfirmJson() => {
        'occurred_date': occurredDate,
        'amount': amount,
        'merchant': merchant,
        'payee_vpa': payeeVpa,
        'utr_ref': utrRef,
        'tx_type': txType,
        'category': category,
        'raw_narration': rawNarration,
        'remember_category': rememberCategory,
      };
}

class StatementPreview {
  const StatementPreview({
    required this.fileName,
    required this.detectedFormat,
    required this.totalRowsParsed,
    required this.newCount,
    required this.duplicateCount,
    required this.totalNewAmount,
    required this.rows,
  });

  final String fileName;
  final String detectedFormat;
  final int totalRowsParsed;
  final int newCount;
  final int duplicateCount;
  final double totalNewAmount;
  final List<StatementRowPreview> rows;

  factory StatementPreview.fromJson(Map<String, dynamic> json) {
    return StatementPreview(
      fileName: (json['file_name'] as String?) ?? 'statement',
      detectedFormat: (json['detected_format'] as String?) ?? 'pdf',
      totalRowsParsed: (json['total_rows_parsed'] as num?)?.toInt() ?? 0,
      newCount: (json['new_count'] as num?)?.toInt() ?? 0,
      duplicateCount: (json['duplicate_count'] as num?)?.toInt() ?? 0,
      totalNewAmount: (json['total_new_amount'] as num?)?.toDouble() ?? 0,
      rows: ((json['rows'] as List<dynamic>?) ?? [])
          .map((e) => StatementRowPreview.fromJson(e as Map<String, dynamic>))
          .toList(),
    );
  }
}

class StatementConfirmResult {
  const StatementConfirmResult({
    required this.importedCount,
    required this.skippedDuplicates,
    required this.totalImportedAmount,
  });

  final int importedCount;
  final int skippedDuplicates;
  final double totalImportedAmount;

  factory StatementConfirmResult.fromJson(Map<String, dynamic> json) {
    return StatementConfirmResult(
      importedCount: (json['imported_count'] as num?)?.toInt() ?? 0,
      skippedDuplicates: (json['skipped_duplicates'] as num?)?.toInt() ?? 0,
      totalImportedAmount:
          (json['total_imported_amount'] as num?)?.toDouble() ?? 0,
    );
  }
}

class StatementScanProgress {
  const StatementScanProgress({
    required this.label,
    required this.done,
    required this.total,
    required this.pct,
    required this.found,
    required this.finished,
  });

  final String label;
  final int done;
  final int total;
  final int pct;
  final int found;
  final bool finished;
}