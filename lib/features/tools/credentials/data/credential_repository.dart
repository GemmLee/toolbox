import 'package:path/path.dart' as p;
import 'package:sqflite/sqflite.dart';

import '../logic/credential_rules.dart';
import 'credential_models.dart';
import 'credential_schema.dart';

/// 证件库入口：独立于题库的 `credentials.db`，避免迁移版本号耦合。
class CredentialDb {
  CredentialDb._(this.db);

  final Database db;

  static CredentialDb? _instance;

  static Future<CredentialDb> instance({String? path}) async {
    final existing = _instance;
    if (existing != null && path == null) return existing;
    final file = path ?? p.join(await getDatabasesPath(), 'credentials.db');
    final db = await databaseFactory.openDatabase(
      file,
      options: OpenDatabaseOptions(
        version: credentialSchemaVersion,
        onCreate: (db, version) => migrateCredential(db, 0, version),
        onUpgrade: (db, from, to) => migrateCredential(db, from, to),
      ),
    );
    final instance = CredentialDb._(db);
    if (path == null) _instance = instance;
    return instance;
  }

  Future<void> close() async {
    _instance = null;
    await db.close();
  }
}

/// 证件与资格仓库：所有 SQL 集中在此，UI 只调用本类。
class CredentialRepository {
  CredentialRepository(this.db);

  final Database db;

  static const String columns =
      'id, category, name, level, honor_type, ownership, acquired_at, '
      'expires_at, validity_value, validity_unit, notes, created_at, updated_at';

  /// 列表：分类与关键词都在 SQL 过滤（`LIKE ? ESCAPE '\'`）。
  Future<List<Credential>> list({
    CredentialCategory? category,
    String? search,
  }) async {
    final where = <String>[];
    final args = <Object?>[];
    if (category != null) {
      where.add('category = ?');
      args.add(category.key);
    }
    final keyword = search?.trim() ?? '';
    if (keyword.isNotEmpty) {
      const escaped = 'name LIKE ? ESCAPE \'\\\' '
          'OR level LIKE ? ESCAPE \'\\\' '
          'OR honor_type LIKE ? ESCAPE \'\\\' '
          'OR notes LIKE ? ESCAPE \'\\\'';
      where.add('($escaped)');
      final pattern = '%${escapeCredentialLike(keyword)}%';
      args.addAll(<Object?>[pattern, pattern, pattern, pattern]);
    }
    final clause = where.isEmpty ? '' : ' WHERE ${where.join(' AND ')}';
    final rows = await db.rawQuery(
      'SELECT $columns FROM credentials$clause '
      'ORDER BY acquired_at DESC, id DESC',
      args,
    );
    return rows.map(Credential.fromRow).toList(growable: false);
  }

  Future<Credential?> byId(int id) async {
    final rows = await db.rawQuery(
      'SELECT $columns FROM credentials WHERE id = ?',
      <Object?>[id],
    );
    if (rows.isEmpty) return null;
    return Credential.fromRow(rows.first);
  }

  Future<Credential> create(CredentialInput input, {DateTime? now}) async {
    final normalized = normalizeCredentialInput(input);
    final error = validateCredentialInput(normalized, today: now);
    if (error != null) throw CredentialValidationError(error);
    final stamp = formatCredentialTimestamp(now ?? DateTime.now());
    final row = <String, Object?>{
      ...normalized.toRow(),
      'created_at': stamp,
      'updated_at': stamp,
    };
    final id = await db.insert('credentials', row);
    return (await byId(id))!;
  }

  Future<Credential> update(int id, CredentialInput input, {DateTime? now}) async {
    final normalized = normalizeCredentialInput(input);
    final error = validateCredentialInput(normalized, today: now);
    if (error != null) throw CredentialValidationError(error);
    final existing = await byId(id);
    if (existing == null) throw CredentialNotFoundError(id);
    final row = <String, Object?>{
      ...normalized.toRow(),
      'created_at': existing.createdAt,
      'updated_at': formatCredentialTimestamp(now ?? DateTime.now()),
    };
    await db.update('credentials', row, where: 'id = ?', whereArgs: <Object?>[id]);
    return (await byId(id))!;
  }

  Future<void> delete(int id) async {
    await db.delete('credentials', where: 'id = ?', whereArgs: <Object?>[id]);
  }

  /// 恢复备份时整表覆盖：由备份仓库在事务内调用。
  Future<void> insertRestored(Map<String, Object?> row) async {
    await db.insert('credentials', row);
  }

  Future<void> clear() async {
    await db.delete('credentials');
  }
}

/// 表单校验失败。
class CredentialValidationError implements Exception {
  const CredentialValidationError(this.message);

  final String message;

  @override
  String toString() => message;
}

class CredentialNotFoundError implements Exception {
  const CredentialNotFoundError(this.id);

  final int id;

  @override
  String toString() => '未找到证件记录 $id';
}
