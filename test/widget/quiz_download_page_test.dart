import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:toolbox/core/platform/browser_opener.dart';
import 'package:toolbox/features/tools/quiz/logic/quiz_remote_index.dart';
import 'package:toolbox/features/tools/quiz/ui/quiz_download_page.dart';
import 'package:toolbox/features/user/app_update_service.dart'
    show kReleasePageUrl;
import '../support/test_env.dart';

/// 刷题助手「下载」页：标题栏避开状态栏、只列题库、失败可重试。
void main() {
  installCleanEnv();

  const statusTop = 44.0;

  http.Response indexBody() => http.Response(
        jsonEncode(<String, dynamic>{
          'files': <Object?>[
            <String, Object?>{
              'id': 'bank-1',
              'title': '示例题库',
              'file': '示例题库.json',
              'questions': 10,
              'types': <String, Object?>{'single': 10},
              'size': 2048,
            },
          ],
        }),
        200,
        headers: <String, String>{'content-type': 'application/json'},
      );

  QuizIndexService okService() => QuizIndexService(
        client: MockClient((_) async => indexBody()),
        baseUrl: QuizIndexService.kPagesResourceBaseUrl,
        fallbackBaseUrl: QuizIndexService.kDefaultQuizResourceBaseUrl,
      );

  /// 模拟 44 逻辑像素的状态栏，验证标题栏与内容都不会顶到状态栏下面。
  Widget host(Widget page) => MaterialApp(
        home: Builder(
          builder: (context) => MediaQuery(
            data: MediaQuery.of(context)
                .copyWith(padding: const EdgeInsets.only(top: statusTop)),
            child: page,
          ),
        ),
      );

  testWidgets('标题栏与内容都在状态栏下方，顶部有主题色装饰', (tester) async {
    final service = okService();
    await tester.pumpWidget(host(DownloadStationPage(indexService: service)));
    await tester.pumpAndSettle();

    final title = tester.getRect(find.text('题库资源'));
    expect(title.top, greaterThanOrEqualTo(statusTop));
    final hero =
        tester.getRect(find.byKey(const ValueKey('download-station-hero')));
    expect(hero.top, greaterThanOrEqualTo(title.bottom));
    final row = tester
        .getRect(find.byKey(const ValueKey('download-station-bank-bank-1')));
    expect(row.top, greaterThanOrEqualTo(hero.bottom));
    expect(
        find.byKey(const ValueKey('download-station-refresh')), findsOneWidget);
    service.dispose();
  });

  testWidgets('只列题库，没有安装包入口；点下载交给浏览器', (tester) async {
    const channel = MethodChannel('toolbox/quiz-download-test');
    final opened = <String>[];
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      channel,
      (call) async {
        opened.add(call.arguments['url'] as String);
        return true;
      },
    );
    addTearDown(() => tester.binding.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, null));

    final service = okService();
    await tester.pumpWidget(host(DownloadStationPage(
      indexService: service,
      opener: BrowserOpener(channel: channel),
    )));
    await tester.pumpAndSettle();

    expect(find.text('示例题库'), findsOneWidget);
    expect(find.text('10 题 · 单选 10 · 2 KB'), findsOneWidget);
    expect(find.text('1 个在线题库'), findsOneWidget);
    expect(find.textContaining('共 10 题'), findsOneWidget);
    expect(find.byKey(const ValueKey('download-station-apk')), findsNothing);
    expect(find.text('下载安装包'), findsNothing);

    await tester
        .tap(find.byKey(const ValueKey('download-station-bank-bank-1')));
    await tester.pumpAndSettle();

    expect(opened, <String>[
      '${QuizIndexService.kPagesResourceBaseUrl}quiz-bank/%E7%A4%BA%E4%BE%8B%E9%A2%98%E5%BA%93.json',
    ]);
    service.dispose();
  });

  testWidgets('索引失败时显示原因，重试成功后切到列表', (tester) async {
    var call = 0;
    final service = QuizIndexService(
      client: MockClient((_) async {
        call++;
        return call == 1 ? http.Response('bad gateway', 500) : indexBody();
      }),
      baseUrl: QuizIndexService.kPagesResourceBaseUrl,
    );
    await tester.pumpWidget(host(DownloadStationPage(indexService: service)));
    await tester.pumpAndSettle();

    expect(find.text('资源站暂时不可用，请稍后重试'), findsOneWidget);
    expect(find.byKey(const ValueKey('download-station-list')), findsNothing);

    await tester.tap(find.byKey(const ValueKey('download-station-retry')));
    await tester.pumpAndSettle();

    expect(find.byKey(const ValueKey('download-station-list')), findsOneWidget);
    expect(find.text('示例题库'), findsOneWidget);
    service.dispose();
  });

  testWidgets('已有列表时刷新失败不清空，只提示原因', (tester) async {
    var call = 0;
    final service = QuizIndexService(
      client: MockClient((_) async {
        call++;
        return call == 1 ? indexBody() : http.Response('error', 500);
      }),
      baseUrl: QuizIndexService.kPagesResourceBaseUrl,
    );
    await tester.pumpWidget(host(DownloadStationPage(indexService: service)));
    await tester.pumpAndSettle();
    expect(find.text('示例题库'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('download-station-refresh')));
    await tester.pumpAndSettle();

    expect(find.text('示例题库'), findsOneWidget);
    expect(find.text('资源站暂时不可用，请稍后重试'), findsOneWidget);
    // 等 toast 自己消失，避免用例结束时还挂着定时器。
    await tester.pump(const Duration(seconds: 3));
    await tester.pumpAndSettle();
    service.dispose();
  });

  test('索引拉不到资源站时降级 R2，下载链接随之切换', () async {
    var call = 0;
    final index = QuizIndexService(
      client: MockClient((request) async {
        call++;
        if (call == 1) return http.Response('not found', 404);
        return http.Response(
          jsonEncode(<String, dynamic>{
            'files': <Object?>[
              <String, Object?>{
                'id': 'bank-2',
                'title': '回退题库',
                'file': 'b.json',
              },
            ],
          }),
          200,
          headers: <String, String>{'content-type': 'application/json'},
        );
      }),
      baseUrl: QuizIndexService.kPagesResourceBaseUrl,
      fallbackBaseUrl: QuizIndexService.kDefaultQuizResourceBaseUrl,
    );
    final files = await index.fetch();
    expect(files.single.title, '回退题库');
    expect(index.usedBaseUrl, QuizIndexService.kDefaultQuizResourceBaseUrl);
    expect(files.single.downloadUrl(index.usedBaseUrl),
        'https://xmonline-sgcc.r2.dev/quiz-bank/b.json');
    index.dispose();
    // 发布页常量仍是关于页 / 更新服务的单一来源。
    expect(kReleasePageUrl, 'https://github.com/GemmLee/toolbox/releases');
  });
}
