import '../data/credential_repository.dart';

/// 证件模块的仓库入口（进程内缓存，避免重复打开数据库）。
class CredentialServices {
  CredentialServices._();

  /// 测试注入：widget 测试里无法使用 sqflite 插件工厂。
  static CredentialRepository? testRepo;

  static Future<CredentialRepository>? _future;

  static Future<CredentialRepository> repo() {
    final injected = testRepo;
    if (injected != null) return Future<CredentialRepository>.value(injected);
    return _future ??= CredentialDb.instance().then(
      (db) => CredentialRepository(db.db),
    );
  }

  static void reset() {
    _future = null;
    testRepo = null;
  }
}
