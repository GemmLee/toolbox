import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:toolbox/features/tools/mini_games/mini_games_page.dart';

import '../support/test_env.dart';

void main() {
  installCleanEnv();

  testWidgets('小游戏容器展示象棋卡片并保留添加入口', (tester) async {
    await tester.pumpWidget(const MaterialApp(home: MiniGamesPage()));
    await tester.pumpAndSettle();

    expect(find.text('小游戏'), findsOneWidget);
    expect(find.byKey(const ValueKey('mini-game-card-chess')), findsOneWidget);
    expect(find.byKey(const ValueKey('mini-game-add-card')), findsOneWidget);
    expect(find.text('红方走子'), findsNothing);

    // 点卡片进入象棋，返回后仍是卡片列表。
    await tester.tap(find.byKey(const ValueKey('mini-game-card-chess')));
    await tester.pumpAndSettle();
    expect(find.text('红方走子'), findsOneWidget);
    await tester.tap(find.byType(BackButton));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('mini-game-card-chess')), findsOneWidget);

    // 管理弹窗勾选仍生效。
    await tester.tap(find.byKey(const ValueKey('mini-games-manage')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('mini-game-check-chess')), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('mini-game-picker-confirm')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('mini-game-card-chess')), findsOneWidget);
  });
}
