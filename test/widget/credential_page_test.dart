import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:toolbox/features/tools/credentials/data/credential_models.dart';
import 'package:toolbox/features/tools/credentials/data/credential_repository.dart';
import 'package:toolbox/features/tools/credentials/data/credential_schema.dart';
import 'package:toolbox/features/tools/credentials/ui/credential_page.dart';
import 'package:toolbox/features/tools/credentials/ui/credential_services.dart';

import '../support/test_env.dart';

Future<CredentialRepository> openRepo() async {
  sqfliteFfiInit();
  final db = await databaseFactoryFfiNoIsolate.openDatabase(
    inMemoryDatabasePath,
    options: OpenDatabaseOptions(singleInstance: false),
  );
  await migrateCredential(db, 0, credentialSchemaVersion);
  return CredentialRepository(db);
}

Future<void> seed(CredentialRepository repo) async {
  final now = DateTime.utc(2026, 11, 28, 9, 30, 0);
  await repo.create(
    const CredentialInput(
      category: CredentialCategory.certificate,
      name: '注册安全工程师',
      level: '中级',
      honorType: null,
      ownership: null,
      acquiredAt: '2024-01-01',
      expiresAt: '2027-01-01',
      validityValue: '3',
      validityUnit: ValidityUnit.year,
      notes: '',
    ),
    now: now,
  );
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
}

Widget buildPage() => const MaterialApp(home: CredentialPage());

void main() {
  setUp(() async {
    mockPrefs();
    await useChineseUi();
    CredentialServices.testRepo = await openRepo();
    await seed(CredentialServices.testRepo!);
  });

  tearDown(() {
    CredentialServices.reset();
    restoreSystemLanguage();
  });

  testWidgets('首页展示卡片与统计', (tester) async {
    await tester.pumpWidget(buildPage());
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('credential-list')), findsOneWidget);
    expect(find.text('注册安全工程师'), findsOneWidget);
    expect(find.text('优秀员工'), findsOneWidget);
    expect(find.text('长期有效'), findsOneWidget);
    expect(find.byKey(const ValueKey('credential-add')), findsOneWidget);
    expect(find.byKey(const ValueKey('credential-backup')), findsOneWidget);
  });

  testWidgets('类别筛选与搜索可组合', (tester) async {
    await tester.pumpWidget(buildPage());
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('credential-filter-honor')));
    await tester.pumpAndSettle();
    expect(find.text('优秀员工'), findsOneWidget);
    expect(find.text('注册安全工程师'), findsNothing);

    await tester.tap(find.byKey(const ValueKey('credential-filter-all')));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byKey(const ValueKey('credential-search')),
      '不存在',
    );
    await tester.pumpAndSettle();
    expect(find.text('未找到匹配记录'), findsOneWidget);
  });

  testWidgets('切到获取时间排序并反向', (tester) async {
    await tester.pumpWidget(buildPage());
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('credential-sort-acquired')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('credential-sort-direction')),
        findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('credential-sort-direction')));
    await tester.pumpAndSettle();
    expect(
        find.byKey(const ValueKey('credential-sort-acquired')), findsOneWidget);
  });

  testWidgets('新增记录后返回首页可见', (tester) async {
    await tester.pumpWidget(buildPage());
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('credential-add')));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byKey(const ValueKey('credential-edit-name')),
      '一级建造师',
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('credential-edit-save')));
    await tester.pumpAndSettle();
    expect(find.text('一级建造师'), findsOneWidget);
    expect((await CredentialServices.testRepo!.list()).length, 3);
  });

  testWidgets('编辑页荣誉类别显示荣誉类型与归属', (tester) async {
    await tester.pumpWidget(buildPage());
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('credential-add')));
    await tester.pumpAndSettle();
    await tester
        .tap(find.byKey(const ValueKey('credential-edit-category-honor')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('credential-edit-honor-type')),
        findsOneWidget);
    expect(find.byKey(const ValueKey('credential-edit-ownership-team')),
        findsOneWidget);
    expect(find.byKey(const ValueKey('credential-edit-expires')), findsNothing);
  });

  testWidgets('期限输入联动有效期至', (tester) async {
    await tester.pumpWidget(buildPage());
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('credential-add')));
    await tester.pumpAndSettle();
    // 日期字段只读，测试直接改 controller 模拟选中的日期。
    tester
        .widget<TextField>(
          find.byKey(const ValueKey('credential-edit-acquired')),
        )
        .controller!
        .text = '2024-01-31';
    await tester.enterText(
      find.byKey(const ValueKey('credential-edit-validity')),
      '1',
    );
    await tester.pumpAndSettle();
    final expires = tester.widget<TextField>(
      find.byKey(const ValueKey('credential-edit-expires')),
    );
    expect(expires.controller!.text, '2025-01-31');
  });

  testWidgets('编辑页删除记录需二次确认', (tester) async {
    await tester.pumpWidget(buildPage());
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('credential-card-1')));
    await tester.pumpAndSettle();
    expect(
        find.byKey(const ValueKey('credential-edit-delete')), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('credential-edit-delete')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('credential-delete-confirm')));
    await tester.pumpAndSettle();
    expect(find.text('注册安全工程师'), findsNothing);
    expect((await CredentialServices.testRepo!.list()).length, 1);
  });

  testWidgets('荣誉归属分段保持紧凑宽度', (tester) async {
    await tester.pumpWidget(buildPage());
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('credential-add')));
    await tester.pumpAndSettle();
    await tester
        .tap(find.byKey(const ValueKey('credential-edit-category-honor')));
    await tester.pumpAndSettle();
    final size = tester.getSize(
      find.byKey(const ValueKey('credential-edit-ownership')),
    );
    expect(size.width, lessThan(240));
  });

  testWidgets('卡片自带圆角，不依赖拖拽代理层裁剪', (tester) async {
    await tester.pumpWidget(buildPage());
    await tester.pumpAndSettle();
    final container = tester.widget<Container>(
      find.ancestor(
        of: find.text('注册安全工程师'),
        matching: find.byType(Container),
      ),
    );
    expect((container.decoration as BoxDecoration?)?.borderRadius, isNotNull);
  });

  testWidgets('历史字符串颜色键不会导致再次进入或保存崩溃', (tester) async {
    mockPrefs(<String, Object>{
      'credentials_view':
          '{"sortMode":"custom","direction":"desc","order":[1,2],'
              '"colors":{"1":"cobalt"}}',
    });
    await tester.pumpWidget(buildPage());
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('credential-list')), findsOneWidget);
    expect(find.text('注册安全工程师'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('credential-card-1')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('credential-edit-save')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('credential-list')), findsOneWidget);
    expect((await CredentialServices.testRepo!.list()).length, 2);
  });
}
