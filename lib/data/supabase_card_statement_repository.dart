import 'package:supabase_flutter/supabase_flutter.dart';

import 'repositories.dart';

class SupabaseCardStatementRepository implements CardStatementRepository {
  SupabaseCardStatementRepository(this._client);

  final SupabaseClient _client;

  @override
  Future<List<CardStatementImport>> list() async {
    final raw = await _client.rpc('card_statement_web_list');
    final response = Map<String, dynamic>.from(raw as Map);
    if (response['status'] != 'ok') throw StateError('無法讀取電子帳單');
    final items = response['items'];
    return [
      if (items is List)
        for (final item in items)
          if (item is Map)
            CardStatementImport.fromJson(Map<String, dynamic>.from(item)),
    ];
  }

  @override
  Future<CardStatementActionResult> act(String importId, String action) async {
    try {
      final response = await _client.functions.invoke(
        'card-statement-actions',
        body: {'action': action, 'importId': importId},
      );
      final data = response.data;
      final json = data is Map
          ? Map<String, dynamic>.from(data)
          : const <String, dynamic>{};
      return CardStatementActionResult(
        ok: json['ok'] == true,
        message: json['message'] as String? ?? '已處理',
      );
    } on FunctionException catch (error) {
      final details = error.details;
      final message = details is Map ? details['message'] as String? : null;
      return CardStatementActionResult(
        ok: false,
        message: message ?? '處理失敗（${error.status}）',
      );
    }
  }
}
