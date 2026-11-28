import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:toolbox/features/tools/credentials/logic/credential_preferences.dart';

void main() {
  test('JSON 往返后颜色键仍按记录 id 还原', () {
    const prefs = CredentialPreferences(
      order: <int>[7, 3],
      colors: <int, String>{7: 'teal'},
    );
    final raw = <String, dynamic>{
      'sortMode': prefs.sortMode.key,
      'direction': prefs.direction.key,
      'order': prefs.order,
      'colors': prefs.colors.map(
        (key, value) => MapEntry<String, String>('$key', value),
      ),
    };
    final loaded = CredentialPreferences.load(
      jsonDecode(jsonEncode(raw)) as Map<String, dynamic>,
    );

    expect(loaded.order, <int>[7, 3]);
    expect(loaded.colors, <int, String>{7: 'teal'});
  });

  test('数值键与非法键混合时安全跳过', () {
    final loaded = CredentialPreferences.load(<String, dynamic>{
      'order': <Object?>[1, '2', 'x', null],
      'colors': <Object?, Object?>{3: 'amber', '4': 'cobalt', 'x': 'teal'},
    });

    expect(loaded.order, <int>[1, 2]);
    expect(loaded.colors, <int, String>{3: 'amber', 4: 'cobalt'});
  });
}
