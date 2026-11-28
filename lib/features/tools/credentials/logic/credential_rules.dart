import 'dart:math' as math;

import '../data/credential_models.dart';

/// 到期状态：与桌面端 `src/utils/expiry.ts` 同一口径。
enum CredentialExpiryState {
  permanent,
  normal,
  expiring,
  today,
  expired,
  invalid;

  String get label => switch (this) {
        CredentialExpiryState.permanent => '长期有效',
        CredentialExpiryState.normal => '未到期',
        CredentialExpiryState.expiring => '即将到期',
        CredentialExpiryState.today => '今天到期',
        CredentialExpiryState.expired => '已逾期',
        CredentialExpiryState.invalid => '日期异常',
      };
}

class CredentialExpiry {
  const CredentialExpiry(this.state, this.days, this.text);

  final CredentialExpiryState state;
  final int days;

  /// 展示文案：「长期有效」/「剩余 12 天」/「今天到期」/「已逾期 3 天」。
  final String text;

  bool get isUrgent =>
      state == CredentialExpiryState.expiring ||
      state == CredentialExpiryState.today ||
      state == CredentialExpiryState.expired;
}

/// 30 天内视为「即将到期」，与桌面端一致。
const int kCredentialExpiringDays = 30;

/// 严格解析 `YYYY-MM-DD`；拒绝全角、时间后缀与非法公历日期。
DateTime? parseCredentialDate(String? value) {
  if (value == null || value.length != 10) return null;
  final re = RegExp(r'^\d{4}-\d{2}-\d{2}$');
  if (!re.hasMatch(value)) return null;
  final year = int.tryParse(value.substring(0, 4));
  final month = int.tryParse(value.substring(5, 7));
  final day = int.tryParse(value.substring(8, 10));
  if (year == null || month == null || day == null) return null;
  if (year < 1 || month < 1 || month > 12 || day < 1) return null;
  try {
    final date = DateTime(year, month, day);
    if (date.year != year || date.month != month || date.day != day) return null;
    return date;
  } on Object {
    return null;
  }
}

/// 格式化为 `YYYY-MM-DD`。
String formatCredentialDate(DateTime date) =>
    '${date.year.toString().padLeft(4, '0')}-'
    '${date.month.toString().padLeft(2, '0')}-'
    '${date.day.toString().padLeft(2, '0')}';

/// 桌面端要求 UTC RFC3339 秒精度 + Z；Dart 默认带毫秒，这里去掉。
String formatCredentialTimestamp(DateTime now) {
  final utc = now.toUtc().toIso8601String();
  final dot = utc.indexOf('.');
  return '${dot < 0 ? utc : utc.substring(0, dot)}Z';
}

int _daysInMonth(int year, int month) =>
    DateTime(year, month + 1, 0).day;

/// 日历月加法：月末自动夹取，如 2024-01-31 + 1 个月 = 2024-02-29。
DateTime addCalendarMonths(DateTime date, int months) {
  final target = DateTime(date.year, date.month + months, 1);
  final day = math.min(date.day, _daysInMonth(target.year, target.month));
  return DateTime(target.year, target.month, day);
}

/// 解析期限字符串为「百分之一单位」的整数，拒绝超过两位小数与非正数。
int? parseValidityCents(String? raw) {
  if (raw == null) return null;
  final text = raw.trim();
  if (text.isEmpty) return null;
  final match = RegExp(r'^\d+(?:\.\d{1,2})?$').firstMatch(text);
  if (match == null) return null;
  final parts = text.split('.');
  final whole = int.tryParse(parts[0]);
  if (whole == null) return null;
  final fraction = parts.length == 2 ? int.parse(parts[1].padRight(2, '0')) : 0;
  final cents = whole * 100 + fraction;
  return cents > 0 ? cents : null;
}

/// 由「获取日期 + 期限」推算有效期至，返回 `YYYY-MM-DD`。
String? computeExpiryFromValidity(
  String? acquiredAt,
  String? validityValue,
  ValidityUnit? unit,
) {
  final acquired = parseCredentialDate(acquiredAt);
  final cents = parseValidityCents(validityValue);
  if (acquired == null || cents == null || unit == null) return null;
  final months = (cents * (unit == ValidityUnit.year ? 12 : 1) + 50) ~/ 100;
  if (months < 1) return null;
  return formatCredentialDate(addCalendarMonths(acquired, months));
}

/// 表单校验：返回第一条错误文案，null 表示通过。
///
/// [today] 可注入，便于测试固定「今天」。
String? validateCredentialInput(
  CredentialInput input, {
  DateTime? today,
}) {
  final name = input.name.trim();
  if (name.isEmpty || name.charactersLength > 120) {
    return '名称需为 1–120 个字符';
  }
  final level = input.level?.trim();
  if (level != null && level.charactersLength > 60) {
    return '级别最多 60 个字符';
  }

  final honorType = input.honorType?.trim();
  if (input.category == CredentialCategory.honor) {
    if (honorType == null || honorType.isEmpty || honorType.charactersLength > 60) {
      return '荣誉需填写 1–60 个字符的荣誉类型';
    }
    if (input.ownership == null) return '荣誉需选择归属';
  } else if (honorType != null || input.ownership != null) {
    return '荣誉类型与归属仅荣誉可用';
  }

  final acquired = parseCredentialDate(input.acquiredAt);
  if (acquired == null) return '获取日期格式应为 YYYY-MM-DD';
  final reference = today ?? DateTime.now();
  final todayOnly = DateTime(reference.year, reference.month, reference.day);
  if (acquired.isAfter(todayOnly)) return '获取日期不能晚于今天';

  final expires = parseCredentialDate(input.expiresAt);
  if (input.expiresAt != null) {
    if (expires == null) return '有效期至格式应为 YYYY-MM-DD';
    if (expires.isBefore(acquired)) return '有效期至不能早于获取日期';
  }

  final cents = parseValidityCents(input.validityValue);
  if ((input.validityValue == null) != (input.validityUnit == null)) {
    return '期限数值与单位需同时填写';
  }
  if (input.validityValue != null && cents == null) {
    return '期限需为正数，最多两位小数';
  }

  if (input.category == CredentialCategory.honor ||
      input.category == CredentialCategory.title) {
    if (expires != null || cents != null) return '该类别不记录有效期';
  }

  if (cents != null) {
    if (expires == null) return '填写期限后需同时给出有效期至';
    final expected = computeExpiryFromValidity(
      input.acquiredAt,
      input.validityValue,
      input.validityUnit,
    );
    if (expected == null || expected != input.expiresAt) {
      return '有效期至与期限不一致，请重新设置';
    }
  }

  if (input.notes.charactersLength > 2000) return '备注最多 2000 个字符';
  return null;
}

/// 归一化表单输入：trim 文本、按类别清空互斥字段。
CredentialInput normalizeCredentialInput(CredentialInput input) {
  final category = input.category;
  final honorOnly = category == CredentialCategory.honor;
  final expirable = category.hasExpiry;
  return CredentialInput(
    category: category,
    name: input.name.trim(),
    level: input.level == null ? null : input.level!.trim().isEmpty ? null : input.level!.trim(),
    honorType: honorOnly ? input.honorType?.trim() : null,
    ownership: honorOnly ? input.ownership : null,
    acquiredAt: input.acquiredAt,
    expiresAt: expirable ? input.expiresAt : null,
    validityValue: expirable ? input.validityValue : null,
    validityUnit: expirable ? input.validityUnit : null,
    notes: input.notes,
  );
}

/// 计算倒计时；无有效期或不支持期限的类别固定「长期有效」。
CredentialExpiry credentialExpiryOf(
  CredentialCategory category,
  String? expiresAt, {
  DateTime? today,
}) {
  if (!category.hasExpiry || expiresAt == null || expiresAt.isEmpty) {
    return const CredentialExpiry(
      CredentialExpiryState.permanent,
      0,
      '长期有效',
    );
  }
  final expires = parseCredentialDate(expiresAt);
  if (expires == null) {
    return const CredentialExpiry(
      CredentialExpiryState.invalid,
      0,
      '日期异常',
    );
  }
  final reference = today ?? DateTime.now();
  final days = DateTime(expires.year, expires.month, expires.day)
      .difference(DateTime(reference.year, reference.month, reference.day))
      .inDays;
  if (days < 0) {
    return CredentialExpiry(
      CredentialExpiryState.expired,
      days,
      '已逾期 ${-days} 天',
    );
  }
  if (days == 0) {
    return const CredentialExpiry(CredentialExpiryState.today, 0, '今天到期');
  }
  if (days <= kCredentialExpiringDays) {
    return CredentialExpiry(
      CredentialExpiryState.expiring,
      days,
      '剩余 $days 天',
    );
  }
  return CredentialExpiry(CredentialExpiryState.normal, days, '剩余 $days 天');
}

/// SQL LIKE 转义：`\`、`%`、`_` 按字面匹配。
String escapeCredentialLike(String keyword) => keyword
    .replaceAll('\\', '\\\\')
    .replaceAll('%', '\\%')
    .replaceAll('_', '\\_');
extension on String {
  /// 按 Unicode 标量计数，与桌面端 Rust `chars().count()` 对齐。
  int get charactersLength => runes.length;
}
