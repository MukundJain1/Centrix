import 'package:flutter/foundation.dart';

import '../../core/network/api_client.dart';
import 'vault_models.dart';

class VaultRepository extends ChangeNotifier {
  VaultRepository._();

  static final VaultRepository instance = VaultRepository._();

  final ApiClient _api = ApiClient.instance;
  VaultDashboardData? _data;

  VaultDashboardData? get data => _data;

  Future<VaultDashboardData?> load() async {
    try {
      final offsetMinutes = DateTime.now().timeZoneOffset.inMinutes;
      final uri = Uri(
        path: '/v1/vault',
        queryParameters: {'tz_offset_minutes': '$offsetMinutes'},
      ).toString();
      final body = await _api.send('GET', uri);
      if (body is Map<String, dynamic>) {
        _data = VaultDashboardData.fromJson(body);
        notifyListeners();
        return _data;
      }
    } catch (_) {}
    return _data;
  }

  Future<SavingsGoalItem> createGoal({
    required String title,
    required String goalType,
    required String iconKey,
    required String colorHex,
    required double targetAmount,
    DateTime? targetDate,
    bool pinLocked = false,
    bool isPrimary = false,
  }) async {
    final offsetMinutes = DateTime.now().timeZoneOffset.inMinutes;
    final uri = Uri(
      path: '/v1/vault/goals',
      queryParameters: {'tz_offset_minutes': '$offsetMinutes'},
    ).toString();

    final body = await _api.send(
      'POST',
      uri,
      data: {
        'title': title,
        'goal_type': goalType,
        'icon_key': iconKey,
        'color_hex': colorHex,
        'target_amount': targetAmount,
        if (targetDate != null)
          'target_date':
              '${targetDate.year.toString().padLeft(4, '0')}-${targetDate.month.toString().padLeft(2, '0')}-${targetDate.day.toString().padLeft(2, '0')}',
        'pin_locked': pinLocked,
        'is_primary': isPrimary,
      },
    ) as Map<String, dynamic>;

    final goal = SavingsGoalItem.fromJson(body);
    await load();
    return goal;
  }

  Future<void> deleteGoal(String goalId) async {
    await _api.send('DELETE', '/v1/vault/goals/$goalId');
    await load();
  }

  Future<int?> recordEntry({
    required String goalId,
    required String entryType,
    required double amount,
    String? note,
  }) async {
    final offsetMinutes = DateTime.now().timeZoneOffset.inMinutes;
    final uri = Uri(
      path: '/v1/vault/goals/$goalId/entries',
      queryParameters: {'tz_offset_minutes': '$offsetMinutes'},
    ).toString();

    final body = await _api.send(
      'POST',
      uri,
      data: {
        'entry_type': entryType,
        'amount': amount,
        if (note != null && note.trim().isNotEmpty) 'note': note.trim(),
      },
    ) as Map<String, dynamic>;

    final unlocked = (body['new_milestone_unlocked'] as num?)?.toInt();
    await load();
    return unlocked;
  }
}
