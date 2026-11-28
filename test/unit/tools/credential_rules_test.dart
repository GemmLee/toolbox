import 'package:flutter_test/flutter_test.dart';
import 'package:toolbox/features/tools/credentials/data/credential_models.dart';
import 'package:toolbox/features/tools/credentials/logic/credential_rules.dart';

CredentialInput input({
  CredentialCategory category = CredentialCategory.certificate,
  String name = '注册安全工程师',
  String? level = '中级',
  String? honorType,
  CredentialOwnership? ownership,
  String acquiredAt = '2024-01-31',
  String? expiresAt,
  String? validityValue,
  ValidityUnit? validityUnit,
  String notes = '',
}) =>
    CredentialInput(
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

void main() {
  final today = DateTime(2026, 11, 28);

  group('日期与期限', () {
    test('严格解析 YYYY-MM-DD', () {
      expect(parseCredentialDate('2024-01-31'), isNotNull);
      expect(parseCredentialDate('2024-02-30'), isNull);
      expect(parseCredentialDate('2024/01/31'), isNull);
      expect(parseCredentialDate('２０２４-01-31'), isNull);
      expect(parseCredentialDate('2024-01-31T00:00:00Z'), isNull);
    });

    test('日历月月末夹取', () {
      expect(
        computeExpiryFromValidity('2024-01-31', '1', ValidityUnit.month),
        '2024-02-29',
      );
      expect(
        computeExpiryFromValidity('2024-01-01', '2.5', ValidityUnit.year),
        '2026-07-01',
      );
      expect(
        computeExpiryFromValidity('2024-06-30', '0.5', ValidityUnit.year),
        '2024-12-30',
      );
    });

    test('期限解析拒绝非正数与超过两位小数', () {
      expect(parseValidityCents('2.5'), 250);
      expect(parseValidityCents('0.01'), 1);
      expect(parseValidityCents('0'), isNull);
      expect(parseValidityCents('-1'), isNull);
      expect(parseValidityCents('1.234'), isNull);
    });

    test('时间戳为 UTC 秒精度', () {
      expect(
        formatCredentialTimestamp(DateTime.utc(2026, 11, 28, 9, 30, 15, 999)),
        '2026-11-28T09:30:15Z',
      );
    });
  });

  group('表单校验', () {
    test('证书期限与有效期一致时通过', () {
      final value = input(
        validityValue: '2.5',
        validityUnit: ValidityUnit.year,
        expiresAt: '2026-07-31',
      );
      expect(validateCredentialInput(value, today: today), isNull);
    });

    test('期限与有效期不一致时报错', () {
      final value = input(
        validityValue: '2.5',
        validityUnit: ValidityUnit.year,
        expiresAt: '2027-01-01',
      );
      expect(validateCredentialInput(value, today: today), isNotEmpty);
    });

    test('荣誉必须填荣誉类型与归属且不能有有效期', () {
      final missing = input(
        category: CredentialCategory.honor,
        name: '优秀员工',
        acquiredAt: '2025-01-01',
      );
      expect(validateCredentialInput(missing, today: today), isNotEmpty);
      final valid = input(
        category: CredentialCategory.honor,
        name: '优秀员工',
        acquiredAt: '2025-01-01',
        honorType: '公司级',
        ownership: CredentialOwnership.individual,
      );
      expect(validateCredentialInput(valid, today: today), isNull);
      final withExpiry = valid.copyWith(expiresAt: '2027-01-01');
      expect(validateCredentialInput(withExpiry, today: today), isNotEmpty);
    });

    test('获取日期不能晚于今天', () {
      final value = input(acquiredAt: '2026-11-29');
      expect(validateCredentialInput(value, today: today), contains('今天'));
    });

    test('归一化会按类别清空互斥字段并 trim', () {
      final value = normalizeCredentialInput(
        input(
          category: CredentialCategory.title,
          name: '  高级工程师  ',
          honorType: '不应保留',
          ownership: CredentialOwnership.team,
          expiresAt: '2030-01-01',
          validityValue: '3',
          validityUnit: ValidityUnit.year,
        ),
      );
      expect(value.name, '高级工程师');
      expect(value.honorType, isNull);
      expect(value.ownership, isNull);
      expect(value.expiresAt, isNull);
      expect(value.validityValue, isNull);
    });
  });

  group('倒计时', () {
    test('荣誉与职称长期有效', () {
      final expiry = credentialExpiryOf(
        CredentialCategory.honor,
        '2020-01-01',
        today: today,
      );
      expect(expiry.state, CredentialExpiryState.permanent);
      expect(expiry.text, '长期有效');
    });

    test('30 天内即将到期、当天今天到期、逾期显示天数', () {
      expect(
        credentialExpiryOf(CredentialCategory.certificate, '2026-12-01', today: today)
            .state,
        CredentialExpiryState.expiring,
      );
      expect(
        credentialExpiryOf(CredentialCategory.certificate, '2026-11-28', today: today).text,
        '今天到期',
      );
      expect(
        credentialExpiryOf(CredentialCategory.qualification, '2026-11-25', today: today).text,
        '已逾期 3 天',
      );
    });
  });

  test('LIKE 转义反斜杠与通配符', () {
    expect(escapeCredentialLike(r'a\b%c_d'), r'a\\b\%c\_d');
  });
}
