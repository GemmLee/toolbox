import 'package:flutter/material.dart';

import '../../../../core/storage/local_store.dart';
import '../data/credential_models.dart';

/// 视图偏好：不进数据库备份，与桌面端 localStorage 的
/// `xmtools.credentials-view` 对应。
enum CredentialSortMode {
  custom,
  acquired,
  expires;

  String get key => switch (this) {
        CredentialSortMode.custom => 'custom',
        CredentialSortMode.acquired => 'acquired',
        CredentialSortMode.expires => 'expires',
      };

  String get label => switch (this) {
        CredentialSortMode.custom => '自定义',
        CredentialSortMode.acquired => '获取时间',
        CredentialSortMode.expires => '有效期至',
      };

  static CredentialSortMode fromKey(String? key) => switch (key) {
        'acquired' => CredentialSortMode.acquired,
        'expires' => CredentialSortMode.expires,
        _ => CredentialSortMode.custom,
      };
}

enum CredentialSortDirection {
  asc,
  desc;

  String get key => switch (this) {
        CredentialSortDirection.asc => 'asc',
        CredentialSortDirection.desc => 'desc',
      };

  static CredentialSortDirection fromKey(String? key) => switch (key) {
        'asc' => CredentialSortDirection.asc,
        _ => CredentialSortDirection.desc,
      };
}

/// 卡片色带：六档，与桌面端调色板一一对应。
enum CredentialCardColor {
  cobalt(0xFF3B73E8),
  teal(0xFF159C8C),
  amber(0xFFE8A13A),
  crimson(0xFFD9534F),
  violet(0xFF8B62D6),
  graphite(0xFF5F6B7A);

  const CredentialCardColor(this.value);

  final int value;

  Color get color => Color(value);

  String get key => name;

  static CredentialCardColor fromKey(String? key) =>
      CredentialCardColor.values.firstWhere(
        (color) => color.key == key,
        orElse: () => CredentialCardColor.cobalt,
      );

  static CredentialCardColor defaultFor(CredentialCategory category) =>
      switch (category) {
        CredentialCategory.honor => CredentialCardColor.amber,
        CredentialCategory.qualification => CredentialCardColor.teal,
        CredentialCategory.title => CredentialCardColor.violet,
        CredentialCategory.certificate => CredentialCardColor.cobalt,
      };
}

/// JSON 往返会把 Map 的整型 key 变成字符串，历史落盘两种形态都要能读。
int? _credentialIdOf(Object? value) => switch (value) {
      num() => value.toInt(),
      String() => int.tryParse(value),
      _ => null,
    };

class CredentialPreferences {
  const CredentialPreferences({
    this.sortMode = CredentialSortMode.custom,
    this.direction = CredentialSortDirection.desc,
    this.order = const <int>[],
    this.colors = const <int, String>{},
  });

  final CredentialSortMode sortMode;
  final CredentialSortDirection direction;
  final List<int> order;
  final Map<int, String> colors;

  static const String storeKey = 'credentials_view';

  static CredentialPreferences load(Map<String, dynamic>? raw) {
    if (raw == null) return const CredentialPreferences();
    final order = (raw['order'] as List?)
            ?.map(_credentialIdOf)
            .whereType<int>()
            .toList() ??
        <int>[];
    final colors = <int, String>{};
    (raw['colors'] as Map?)?.forEach((key, value) {
      final id = _credentialIdOf(key);
      if (id != null && value is String) colors[id] = value;
    });
    return CredentialPreferences(
      sortMode: CredentialSortMode.fromKey(raw['sortMode'] as String?),
      direction: CredentialSortDirection.fromKey(raw['direction'] as String?),
      order: order,
      colors: colors,
    );
  }

  static Future<CredentialPreferences> read() async =>
      load(await LocalStore.readMap(storeKey));

  Future<void> save() => LocalStore.writeMap(storeKey, <String, dynamic>{
        'sortMode': sortMode.key,
        'direction': direction.key,
        'order': order,
        'colors': colors.map((key, value) => MapEntry<String, String>('$key', value)),
      });

  CredentialPreferences copyWith({
    CredentialSortMode? sortMode,
    CredentialSortDirection? direction,
    List<int>? order,
    Map<int, String>? colors,
  }) =>
      CredentialPreferences(
        sortMode: sortMode ?? this.sortMode,
        direction: direction ?? this.direction,
        order: order ?? this.order,
        colors: colors ?? this.colors,
      );

  CredentialCardColor colorOf(Credential credential) {
    final saved = colors[credential.id];
    if (saved == null) return CredentialCardColor.defaultFor(credential.category);
    return CredentialCardColor.fromKey(saved);
  }

  /// 删除记录后清理对应偏好。
  CredentialPreferences without(int id) {
    final nextOrder = order.where((value) => value != id).toList();
    final nextColors = Map<int, String>.from(colors)..remove(id);
    return copyWith(order: nextOrder, colors: nextColors);
  }

  /// 恢复备份后保留仍存在的偏好，新记录追加末尾。
  CredentialPreferences synced(Iterable<int> ids) {
    final valid = ids.toSet();
    final nextOrder = order.where(valid.contains).toList();
    for (final id in ids) {
      if (!nextOrder.contains(id)) nextOrder.add(id);
    }
    final nextColors = Map<int, String>.from(colors)
      ..removeWhere((key, _) => !valid.contains(key));
    return copyWith(order: nextOrder, colors: nextColors);
  }
}

/// 按偏好排序：自定义按 id 顺序，其余按日期，缺日期沉底。
List<Credential> sortCredentials(
  List<Credential> source,
  CredentialPreferences prefs,
) {
  final items = List<Credential>.from(source);
  final descending = prefs.direction == CredentialSortDirection.desc;
  switch (prefs.sortMode) {
    case CredentialSortMode.custom:
      final rank = <int, int>{
        for (var i = 0; i < prefs.order.length; i++) prefs.order[i]: i,
      };
      items.sort((a, b) {
        final ai = rank[a.id];
        final bi = rank[b.id];
        if (ai == null && bi == null) return b.id.compareTo(a.id);
        if (ai == null) return 1;
        if (bi == null) return -1;
        return ai.compareTo(bi);
      });
    case CredentialSortMode.acquired:
      items.sort((a, b) => _compareDate(a.acquiredAt, b.acquiredAt, descending));
    case CredentialSortMode.expires:
      items.sort((a, b) => _compareDate(a.expiresAt, b.expiresAt, descending));
  }
  return items;
}

int _compareDate(String? a, String? b, bool descending) {
  if (a == null || a.isEmpty) return b == null || b.isEmpty ? 0 : 1;
  if (b == null || b.isEmpty) return -1;
  final result = a.compareTo(b);
  return descending ? -result : result;
}
