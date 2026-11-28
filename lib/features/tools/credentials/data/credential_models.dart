// 证件与资格的数据模型。
//
// 字段与桌面端 `src/api/credentials.ts` 一一对应：数据库列名、备份 JSON 都
// 使用 snake_case，方便桌面端与手机端互换备份文件。Dart 侧用 camelCase，
// 转换集中在 CredentialInput.toRow / Credential.fromRow。

enum CredentialCategory {
  honor,
  certificate,
  qualification,
  title;

  String get key => switch (this) {
        CredentialCategory.honor => 'honor',
        CredentialCategory.certificate => 'certificate',
        CredentialCategory.qualification => 'qualification',
        CredentialCategory.title => 'title',
      };

  String get label => switch (this) {
        CredentialCategory.honor => '荣誉',
        CredentialCategory.certificate => '证书',
        CredentialCategory.qualification => '资格',
        CredentialCategory.title => '职称',
      };

  static CredentialCategory? fromKey(String? key) => switch (key) {
        'honor' => CredentialCategory.honor,
        'certificate' => CredentialCategory.certificate,
        'qualification' => CredentialCategory.qualification,
        'title' => CredentialCategory.title,
        _ => null,
      };

  /// 只有证书 / 资格参与有效期倒计时。
  bool get hasExpiry =>
      this == CredentialCategory.certificate ||
      this == CredentialCategory.qualification;
}

enum CredentialOwnership {
  team,
  individual;

  String get key => switch (this) {
        CredentialOwnership.team => 'team',
        CredentialOwnership.individual => 'individual',
      };

  String get label => switch (this) {
        CredentialOwnership.team => '团队',
        CredentialOwnership.individual => '个人',
      };

  static CredentialOwnership? fromKey(String? key) => switch (key) {
        'team' => CredentialOwnership.team,
        'individual' => CredentialOwnership.individual,
        _ => null,
      };
}

enum ValidityUnit {
  month,
  year;

  String get key => switch (this) {
        ValidityUnit.month => 'month',
        ValidityUnit.year => 'year',
      };

  String get label => switch (this) {
        ValidityUnit.month => '月',
        ValidityUnit.year => '年',
      };

  static ValidityUnit? fromKey(String? key) => switch (key) {
        'month' => ValidityUnit.month,
        'year' => ValidityUnit.year,
        _ => null,
      };
}

/// 表单提交内容（不含 id 与时间戳）。
class CredentialInput {
  const CredentialInput({
    required this.category,
    required this.name,
    required this.level,
    required this.honorType,
    required this.ownership,
    required this.acquiredAt,
    required this.expiresAt,
    required this.validityValue,
    required this.validityUnit,
    required this.notes,
  });

  factory CredentialInput.empty({CredentialCategory category = CredentialCategory.certificate}) {
    return CredentialInput(
      category: category,
      name: '',
      level: null,
      honorType: null,
      ownership: null,
      acquiredAt: '',
      expiresAt: null,
      validityValue: null,
      validityUnit: null,
      notes: '',
    );
  }

  final CredentialCategory category;
  final String name;
  final String? level;
  final String? honorType;
  final CredentialOwnership? ownership;
  final String acquiredAt;
  final String? expiresAt;
  final String? validityValue;
  final ValidityUnit? validityUnit;
  final String notes;

  CredentialInput copyWith({
    CredentialCategory? category,
    String? name,
    String? level,
    bool clearLevel = false,
    String? honorType,
    bool clearHonorType = false,
    CredentialOwnership? ownership,
    bool clearOwnership = false,
    String? acquiredAt,
    String? expiresAt,
    bool clearExpiresAt = false,
    String? validityValue,
    bool clearValidityValue = false,
    ValidityUnit? validityUnit,
    bool clearValidityUnit = false,
    String? notes,
  }) {
    return CredentialInput(
      category: category ?? this.category,
      name: name ?? this.name,
      level: clearLevel ? null : (level ?? this.level),
      honorType: clearHonorType ? null : (honorType ?? this.honorType),
      ownership: clearOwnership ? null : (ownership ?? this.ownership),
      acquiredAt: acquiredAt ?? this.acquiredAt,
      expiresAt: clearExpiresAt ? null : (expiresAt ?? this.expiresAt),
      validityValue:
          clearValidityValue ? null : (validityValue ?? this.validityValue),
      validityUnit: clearValidityUnit ? null : (validityUnit ?? this.validityUnit),
      notes: notes ?? this.notes,
    );
  }

  /// 数据库列名与桌面端一致。
  Map<String, Object?> toRow() => <String, Object?>{
        'category': category.key,
        'name': name,
        'level': level,
        'honor_type': honorType,
        'ownership': ownership?.key,
        'acquired_at': acquiredAt,
        'expires_at': expiresAt,
        'validity_value': validityValue,
        'validity_unit': validityUnit?.key,
        'notes': notes,
      };

  factory CredentialInput.fromRow(Map<String, Object?> row) => CredentialInput(
        category: CredentialCategory.fromKey(row['category'] as String?) ??
            CredentialCategory.certificate,
        name: row['name'] as String? ?? '',
        level: row['level'] as String?,
        honorType: row['honor_type'] as String?,
        ownership: CredentialOwnership.fromKey(row['ownership'] as String?),
        acquiredAt: row['acquired_at'] as String? ?? '',
        expiresAt: row['expires_at'] as String?,
        validityValue: row['validity_value'] as String?,
        validityUnit: ValidityUnit.fromKey(row['validity_unit'] as String?),
        notes: row['notes'] as String? ?? '',
      );
}

/// 一条完整的证件记录。
class Credential {
  const Credential({
    required this.id,
    required this.category,
    required this.name,
    required this.level,
    required this.honorType,
    required this.ownership,
    required this.acquiredAt,
    required this.expiresAt,
    required this.validityValue,
    required this.validityUnit,
    required this.notes,
    required this.createdAt,
    required this.updatedAt,
  });

  final int id;
  final CredentialCategory category;
  final String name;
  final String? level;
  final String? honorType;
  final CredentialOwnership? ownership;
  final String acquiredAt;
  final String? expiresAt;
  final String? validityValue;
  final ValidityUnit? validityUnit;
  final String notes;
  final String createdAt;
  final String updatedAt;

  CredentialInput get input => CredentialInput(
        category: category,
        name: name,
        level: level,
        honorType: honorType,
        ownership: ownership,
        acquiredAt: acquiredAt,
        expiresAt: expiresAt,
        validityValue: validityValue,
        validityUnit: validityUnit,
        notes: notes,
      );

  factory Credential.fromRow(Map<String, Object?> row) {
    final category =
        CredentialCategory.fromKey(row['category'] as String?) ?? CredentialCategory.certificate;
    return Credential(
      id: (row['id'] as num?)?.toInt() ?? 0,
      category: category,
      name: row['name'] as String? ?? '',
      level: row['level'] as String?,
      honorType: row['honor_type'] as String?,
      ownership: CredentialOwnership.fromKey(row['ownership'] as String?),
      acquiredAt: row['acquired_at'] as String? ?? '',
      expiresAt: row['expires_at'] as String?,
      validityValue: row['validity_value'] as String?,
      validityUnit: ValidityUnit.fromKey(row['validity_unit'] as String?),
      notes: row['notes'] as String? ?? '',
      createdAt: row['created_at'] as String? ?? '',
      updatedAt: row['updated_at'] as String? ?? '',
    );
  }

  /// 与桌面端备份 envelope 内的记录结构完全一致。
  Map<String, Object?> toJson() => <String, Object?>{
        'id': id,
        ...input.toRow(),
        'created_at': createdAt,
        'updated_at': updatedAt,
      };

  static Credential fromJson(Map<String, Object?> json) =>
      Credential.fromRow(json);
}
