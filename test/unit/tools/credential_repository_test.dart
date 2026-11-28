import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:toolbox/features/tools/credentials/data/credential_backup_repository.dart';
import 'package:toolbox/features/tools/credentials/data/credential_models.dart';
import 'package:toolbox/features/tools/credentials/data/credential_repository.dart';
import 'package:toolbox/features/tools/credentials/data/credential_schema.dart';
import 'package:toolbox/features/tools/credentials/logic/credential_preferences.dart';

CredentialInput certificate({
  String name = '注册安全工程师',
  String acquiredAt = '2024-01-01',
  String? expiresAt = '2027-01-01',
  String? validityValue = '3',
  ValidityUnit? validityUnit = ValidityUnit.year,
  String notes = '',
}) =>
    CredentialInput(
      category: CredentialCategory.certificate,
      name: name,
      level: '中级',
      honorType: null,
      ownership: null,
      acquiredAt: acquiredAt,
      expiresAt: expiresAt,
      validityValue: validityValue,
      validityUnit: validityUnit,
      notes: notes,
    );

Future<CredentialRepository> openRepo() async {
  sqfliteFfiInit();
  final db = await databaseFactoryFfi.openDatabase(
    inMemoryDatabasePath,
    options: OpenDatabaseOptions(singleInstance: false),
  );
  await migrateCredential(db, 0, credentialSchemaVersion);
  return CredentialRepository(db);
}

void main() {
  final now = DateTime.utc(2026, 11, 28, 9, 30, 0);

  test('建表带索引与类别约束', () async {
    final repo = await openRepo();
    final indexes = await repo.db.rawQuery(
      "SELECT name FROM sqlite_master WHERE type='index' AND tbl_name='credentials'",
    );
    expect(indexes.map((row) => row['name']), contains('idx_credentials_name'));
    await expectLater(
      repo.db.insert(
        'credentials',
        <String, Object?>{
          'category': 'bad',
          'name': 'x',
          'acquired_at': '2024-01-01',
          'notes': '',
          'created_at': 'x',
          'updated_at': 'x',
        },
      ),
      throwsA(isA<DatabaseException>()),
    );
  });

  test('增删改查与 SQL 搜索过滤（含通配符字面匹配）', () async {
    final repo = await openRepo();
    await repo.create(certificate(name: '安全工程师 A'), now: now);
    await repo.create(certificate(name: '安全工程师 B', notes: '证书编号 A-100'), now: now);
    await repo.create(
      const CredentialInput(
        category: CredentialCategory.honor,
        name: '优秀员工',
        level: null,
        honorType: '公司级',
        ownership: CredentialOwnership.team,
        acquiredAt: '2025-01-01',
        expiresAt: null,
        validityValue: null,
        validityUnit: null,
        notes: '',
      ),
      now: now,
    );

    expect((await repo.list()).length, 3);
    expect((await repo.list(category: CredentialCategory.honor)).single.name, '优秀员工');
    expect((await repo.list(search: '编号 A-100')).single.name, '安全工程师 B');
    expect((await repo.list(search: '%')).length, 0);
    expect((await repo.list(search: '_工程师')).length, 0);
  });

  test('更新保留 id 与 createdAt、刷新 updatedAt', () async {
    final repo = await openRepo();
    final created = await repo.create(certificate(), now: now);
    final updated = await repo.update(
      created.id,
      certificate(name: '更新后的名称'),
      now: now.add(const Duration(days: 1)),
    );
    expect(updated.id, created.id);
    expect(updated.createdAt, created.createdAt);
    expect(updated.updatedAt, isNot(created.updatedAt));
    expect((await repo.list()).single.name, '更新后的名称');
    await repo.delete(created.id);
    expect(await repo.list(), isEmpty);
  });

  test('非法输入不会写库', () async {
    final repo = await openRepo();
    expect(
      repo.create(certificate(validityValue: '3', validityUnit: ValidityUnit.year, expiresAt: null), now: now),
      throwsA(isA<CredentialValidationError>()),
    );
    expect(await repo.list(), isEmpty);
  });

  test('按视图偏好排序，缺有效期沉底', () async {
    final repo = await openRepo();
    final a = await repo.create(
      certificate(name: 'A', acquiredAt: '2024-01-01', expiresAt: '2027-01-01'),
      now: now,
    );
    final b = await repo.create(
      certificate(
        name: 'B',
        acquiredAt: '2025-01-01',
        expiresAt: '2026-01-01',
        validityValue: '1',
      ),
      now: now,
    );
    final permanent = await repo.create(
      certificate(name: 'C', acquiredAt: '2023-01-01', expiresAt: null, validityValue: null, validityUnit: null),
      now: now,
    );
    final items = await repo.list();
    final byExpiry = sortCredentials(
      items,
      const CredentialPreferences(
        sortMode: CredentialSortMode.expires,
        direction: CredentialSortDirection.asc,
      ),
    );
    expect(byExpiry.map((e) => e.id), [b.id, a.id, permanent.id]);
    final custom = sortCredentials(
      items,
      CredentialPreferences(order: [permanent.id, a.id, b.id]),
    );
    expect(custom.map((e) => e.id), [permanent.id, a.id, b.id]);
  });

  group('备份恢复', () {
    test('导出 envelope 与桌面端一致并覆盖恢复', () async {
      final repo = await openRepo();
      final original = await repo.create(certificate(), now: now);
      final backup = CredentialBackupRepository(repo.db);
      final data = await backup.export();
      expect(data['version'], 2);
      expect((data['credentials'] as List).single, containsPair('acquired_at', '2024-01-01'));
      expect(data['exported_at'], matches(RegExp(r'Z$')));

      await repo.create(certificate(name: '多余记录'), now: now);
      expect(await backup.restore(data), 1);
      final restored = await repo.list();
      expect(restored.length, 1);
      expect(restored.single.id, original.id);
      expect(restored.single.createdAt, original.createdAt);
    });

    test('v1 备份补齐期限字段', () async {
      final repo = await openRepo();
      final backup = CredentialBackupRepository(repo.db);
      final count = await backup.restore(<String, dynamic>{
        'version': 1,
        'exported_at': '2026-11-28T09:30:00Z',
        'credentials': <Map<String, Object?>>[
          <String, Object?>{
            'id': 7,
            'category': 'title',
            'name': '高级工程师',
            'level': null,
            'honor_type': null,
            'ownership': null,
            'acquired_at': '2020-01-01',
            'notes': '',
            'created_at': '2026-11-28T09:30:00Z',
            'updated_at': '2026-11-28T09:30:00Z',
          },
        ],
      });
      expect(count, 1);
      final restored = (await repo.list()).single;
      expect(restored.id, 7);
      expect(restored.expiresAt, isNull);
      expect(restored.validityValue, isNull);
    });

    test('非法备份整份拒绝且不破坏原数据', () async {
      final repo = await openRepo();
      await repo.create(certificate(), now: now);
      final backup = CredentialBackupRepository(repo.db);
      expect(
        backup.restore(<String, dynamic>{
          'version': 99,
          'exported_at': '2026-11-28T09:30:00Z',
          'credentials': <Object>[],
        }),
        throwsA(isA<CredentialBackupError>()),
      );
      expect(
        backup.restore(<String, dynamic>{
          'version': 2,
          'exported_at': '2026-11-28T09:30:00Z',
          'credentials': <Map<String, Object?>>[
            <String, Object?>{
              'id': 1,
              'category': 'certificate',
              'name': '坏数据',
              'level': null,
              'honor_type': null,
              'ownership': null,
              'acquired_at': 'not-a-date',
              'expires_at': null,
              'validity_value': null,
              'validity_unit': null,
              'notes': '',
              'created_at': '2026-11-28T09:30:00Z',
              'updated_at': '2026-11-28T09:30:00Z',
            },
          ],
        }),
        throwsA(isA<CredentialBackupError>()),
      );
      expect((await repo.list()).single.name, '注册安全工程师');
    });
  });
}
