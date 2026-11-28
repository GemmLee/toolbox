import 'dart:convert';

import 'package:sqflite/sqflite.dart';

import '../logic/credential_rules.dart';
import 'credential_models.dart';
import 'credential_repository.dart';

/// 证件备份：envelope 与桌面端 `tools/data/backup.rs` 完全一致，
/// `{version, exported_at, credentials}`，可在桌面端与手机端之间互换。
class CredentialBackupRepository {
  CredentialBackupRepository(this.db);

  final Database db;

  static const int currentVersion = 2;
  static const int maxBackupBytes = 5 * 1024 * 1024;

  Future<Map<String, dynamic>> export() async {
    final rows = await db.rawQuery('SELECT ${CredentialRepository.columns} FROM credentials');
    final credentials = rows.map((row) => Credential.fromRow(row).toJson()).toList();
    return <String, dynamic>{
      'version': currentVersion,
      'exported_at': formatCredentialTimestamp(DateTime.now()),
      'credentials': credentials,
    };
  }

  /// 覆盖式恢复：全部校验通过后才开事务清空并逐条写入。
  Future<int> restore(Map<String, dynamic> data) async {
    final version = data['version'];
    if (version is! int || (version != 1 && version != 2)) {
      throw const CredentialBackupError('备份版本不受支持');
    }
    final exportedAt = data['exported_at'];
    if (exportedAt is! String || parseCredentialTimestamp(exportedAt) == null) {
      throw const CredentialBackupError('备份时间格式无效');
    }
    final raw = data['credentials'];
    if (raw is! List) throw const CredentialBackupError('备份结构不完整');

    final credentials = <Credential>[];
    final ids = <int>{};
    for (final entry in raw) {
      if (entry is! Map) throw const CredentialBackupError('备份记录格式无效');
      final row = Map<String, Object?>.from(entry);
      if (version == 1) {
        row.putIfAbsent('expires_at', () => null);
        row.putIfAbsent('validity_value', () => null);
        row.putIfAbsent('validity_unit', () => null);
      }
      final credential = Credential.fromJson(row);
      if (credential.id < 1 || ids.contains(credential.id)) {
        throw const CredentialBackupError('备份记录 id 无效或重复');
      }
      ids.add(credential.id);
      if (parseCredentialTimestamp(credential.createdAt) == null ||
          parseCredentialTimestamp(credential.updatedAt) == null) {
        throw const CredentialBackupError('备份记录时间格式无效');
      }
      final error = validateCredentialInput(credential.input, today: DateTime(9999, 12, 31));
      if (error != null) throw CredentialBackupError(error);
      credentials.add(credential);
    }

    await db.transaction((txn) async {
      await txn.delete('credentials');
      for (final credential in credentials) {
        await txn.insert('credentials', credential.toJson());
      }
    });
    return credentials.length;
  }

  static String encode(Map<String, dynamic> data) =>
      const JsonEncoder.withIndent('  ').convert(data);

  static Map<String, dynamic> decode(String text) {
    final decoded = jsonDecode(text);
    if (decoded is! Map) throw const CredentialBackupError('备份文件不是 JSON 对象');
    return Map<String, dynamic>.from(decoded);
  }
}

/// UTC RFC3339 秒精度校验，拒绝 `-00:00` 与非零偏移。
DateTime? parseCredentialTimestamp(String? value) {
  if (value == null || !value.endsWith('Z')) return null;
  final regex = RegExp(r'^\d{4}-\d{2}-\d{2}T\d{2}:\d{2}:\d{2}Z$');
  if (!regex.hasMatch(value)) return null;
  return DateTime.tryParse(value);
}

class CredentialBackupError implements Exception {
  const CredentialBackupError(this.message);

  final String message;

  @override
  String toString() => message;
}
