import 'package:sqflite/sqflite.dart';

/// 证件库 schema 版本。字段从一开始就对齐桌面端 v2（含期限三字段）。
const int credentialSchemaVersion = 1;

/// 建表语句与桌面端 `core/db.rs` 一致，列名保持 snake_case。
const List<String> credentialCreateTables = <String>[
  '''
  CREATE TABLE credentials (
    id INTEGER PRIMARY KEY AUTOINCREMENT,
    category TEXT NOT NULL CHECK(category IN ('honor','certificate','qualification','title')),
    name TEXT NOT NULL CHECK(length(name) BETWEEN 1 AND 120),
    level TEXT NULL CHECK(level IS NULL OR length(level) <= 60),
    honor_type TEXT NULL CHECK(honor_type IS NULL OR length(honor_type) <= 60),
    ownership TEXT NULL CHECK(ownership IN ('team','individual') OR ownership IS NULL),
    acquired_at TEXT NOT NULL,
    expires_at TEXT NULL CHECK(expires_at IS NULL OR expires_at >= acquired_at),
    validity_value TEXT NULL,
    validity_unit TEXT NULL CHECK(validity_unit IN ('month','year') OR validity_unit IS NULL),
    notes TEXT NOT NULL DEFAULT '' CHECK(length(notes) <= 2000),
    created_at TEXT NOT NULL,
    updated_at TEXT NOT NULL,
    CHECK ((validity_value IS NULL AND validity_unit IS NULL)
        OR (validity_value IS NOT NULL AND validity_unit IS NOT NULL AND expires_at IS NOT NULL)),
    CHECK ((category='honor' AND honor_type IS NOT NULL AND length(honor_type) BETWEEN 1 AND 60
              AND ownership IN ('team','individual') AND expires_at IS NULL
              AND validity_value IS NULL AND validity_unit IS NULL)
        OR (category IN ('certificate','qualification') AND honor_type IS NULL AND ownership IS NULL)
        OR (category='title' AND honor_type IS NULL AND ownership IS NULL AND expires_at IS NULL
              AND validity_value IS NULL AND validity_unit IS NULL))
  )
  ''',
  'CREATE INDEX idx_credentials_category_acquired ON credentials(category, acquired_at DESC)',
  'CREATE INDEX idx_credentials_acquired ON credentials(acquired_at DESC)',
  'CREATE INDEX idx_credentials_name ON credentials(name)',
];

/// 逐级迁移骨架：后续版本在此追加 `if (from < N && to >= N) {...}`。
Future<void> migrateCredential(Database db, int from, int to) async {
  if (from < 1) {
    await createCredentialSchema(db);
    from = 1;
  }
  if (from != to) {
    throw StateError('无法把证件库从 $from 迁移到 $to');
  }
}

Future<void> createCredentialSchema(Database db) async {
  for (final sql in credentialCreateTables) {
    await db.execute(sql);
  }
}
