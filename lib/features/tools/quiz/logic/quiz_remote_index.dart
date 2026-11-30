import 'dart:async';
import 'dart:convert';

import 'package:http/http.dart' as http;

import '../../../../core/network/api_backoff.dart';
import '../../../../core/settings/app_links.dart';
import '../../../../core/settings/settings_controller.dart';
import '../../../../core/settings/tool_texts.dart';
import '../../../../core/storage/local_store.dart';

/// 一条可下载文件（与 quiz-bank/index.json 的 files[] 对应）。
class QuizRemoteFile {
  const QuizRemoteFile({
    required this.id,
    required this.title,
    required this.file,
    this.dir = 'quiz-bank',
    this.category = '题库',
    this.size = 0,
    this.questions = 0,
    this.types = const <String, int>{},
  });

  final String id;
  final String title;

  /// R2 对象名（相对 [dir]）。
  final String file;

  /// bucket 下的目录，缺省 quiz-bank。
  final String dir;
  final String category;
  final int size;
  final int questions;
  final Map<String, int> types;

  factory QuizRemoteFile.fromJson(Map<String, dynamic> json) {
    final rawTypes = json['types'];
    final types = <String, int>{};
    if (rawTypes is Map) {
      rawTypes.forEach((key, value) {
        final n = value is num ? value.toInt() : int.tryParse('$value');
        if (n != null && n > 0) types['$key'] = n;
      });
    }
    return QuizRemoteFile(
      id: (json['id'] ?? '').toString(),
      title: (json['title'] ?? json['file'] ?? '').toString(),
      file: (json['file'] ?? '').toString(),
      dir: (json['dir'] ?? 'quiz-bank').toString(),
      category: (json['category'] ?? '题库').toString(),
      size: json['size'] is num ? (json['size'] as num).toInt() : 0,
      questions:
          json['questions'] is num ? (json['questions'] as num).toInt() : 0,
      types: types,
    );
  }

  Map<String, dynamic> toJson() => <String, dynamic>{
        'id': id,
        'title': title,
        'file': file,
        'dir': dir,
        'category': category,
        'size': size,
        'questions': questions,
        'types': types,
      };

  /// 题数与各题型数量。
  String get metaLabel {
    const labels = <String, String>{
      'single': '单选',
      'multiple': '多选',
      'true_false': '判断',
      'fill': '填空',
      'short': '简答',
    };
    final parts = <String>[];
    if (questions > 0) parts.add('$questions 题');
    types.forEach((key, value) {
      parts.add('${labels[key] ?? key} $value');
    });
    return parts.join(' · ');
  }

  String get sizeLabel {
    if (size <= 0) return '';
    if (size >= 1048576) return '${(size / 1048576).toStringAsFixed(1)} MB';
    return '${(size / 1024).round()} KB';
  }

  /// 完整下载地址，中文文件名做百分号编码。
  String downloadUrl(String baseUrl) {
    final base = baseUrl.endsWith('/')
        ? baseUrl.substring(0, baseUrl.length - 1)
        : baseUrl;
    return '$base/${Uri.encodeComponent(dir)}/${Uri.encodeComponent(file)}';
  }
}

/// 索引拉取异常（消息可直接展示）。
class QuizIndexException implements Exception {
  const QuizIndexException(this.message);

  final String message;

  @override
  String toString() => message;
}

/// 单个站点的失败原因，只在服务内部流转，全部站点都失败后才对外抛出。
class _FetchFailure implements Exception {
  const _FetchFailure({
    required this.message,
    this.statusCode,
    this.retryAfter,
  });

  final String message;
  final int? statusCode;
  final int? retryAfter;

  QuizIndexException get exception => QuizIndexException(message);
}

/// 题库索引服务：依次尝试 [baseUrl]、[fallbackBaseUrl]，取到即止。
class QuizIndexService {
  QuizIndexService({
    http.Client? client,
    this.baseUrl = kDefaultQuizResourceBaseUrl,
    this.fallbackBaseUrl = '',
    this.timeout = const Duration(seconds: 8),
    ApiBackoff? backoff,
  })  : _client = client ?? http.Client(),
        backoff = backoff ?? ApiBackoff();

  /// 线上题库的默认取用链：用户自填的「资源域名」优先，其次资源站，最后 R2。
  factory QuizIndexService.defaultChain({http.Client? client}) {
    final override = baseUrlOverride;
    if (override.isNotEmpty) {
      return QuizIndexService(
        client: client,
        baseUrl: override,
        fallbackBaseUrl: kDefaultQuizResourceBaseUrl,
      );
    }
    return QuizIndexService(
      client: client,
      baseUrl: kPagesResourceBaseUrl,
      fallbackBaseUrl: kDefaultQuizResourceBaseUrl,
    );
  }

  static const String kDefaultQuizResourceBaseUrl =
      'https://xmonline-sgcc.r2.dev';
  static const String kPagesResourceBaseUrl = kAppWebsiteUrl;
  static const String indexDir = 'quiz-bank';
  static const String indexFile = 'index.json';

  /// 用户自填的资源域名；空串表示使用内置站点。
  static String get baseUrlOverride =>
      SettingsController.instance.quizResourceBaseUrl.trim();

  /// 记住资源域名：留空或填内置站点都视为恢复默认。
  static Future<void> saveBaseUrlOverride(String value) async {
    final trimmed = value.trim();
    final isDefault = trimmed.isEmpty ||
        trimmed == kDefaultQuizResourceBaseUrl ||
        _stripSlash(trimmed) == _stripSlash(kPagesResourceBaseUrl);
    await SettingsController.instance
        .setQuizResourceBaseUrl(isDefault ? '' : trimmed);
  }

  static String _stripSlash(String url) =>
      url.endsWith('/') ? url.substring(0, url.length - 1) : url;

  final http.Client _client;
  final String baseUrl;
  final String fallbackBaseUrl;
  final Duration timeout;
  final ApiBackoff backoff;

  String _usedBaseUrl = '';

  /// 实际拉取成功的域名，用于拼接同站点下载直链。
  String get usedBaseUrl => _usedBaseUrl.isEmpty ? baseUrl : _usedBaseUrl;

  String _indexUrlFor(String base) {
    final root = base.endsWith('/') ? base.substring(0, base.length - 1) : base;
    return '$root/$indexDir/$indexFile';
  }

  String get indexUrl => _indexUrlFor(baseUrl);

  /// 逐个站点尝试；全部失败只记一次退避，并把最后站点的状态带回。
  Future<List<QuizRemoteFile>> fetch() async {
    final cooling = backoff.message('quiz-index');
    if (cooling != null) throw QuizIndexException(cooling);
    final candidates = <String>{
      baseUrl,
      if (fallbackBaseUrl.isNotEmpty) fallbackBaseUrl,
    };
    _FetchFailure? last;
    for (final base in candidates) {
      try {
        final files = await _fetchFrom(base);
        _usedBaseUrl = base;
        backoff.noteSuccess('quiz-index');
        return files;
      } on _FetchFailure catch (e) {
        last = e;
      }
    }
    backoff.noteFailure(
      'quiz-index',
      statusCode: last?.statusCode,
      retryAfter: last?.retryAfter,
    );
    throw last?.exception ?? QuizIndexException(tr('网络请求失败，请稍后重试'));
  }

  Future<List<QuizRemoteFile>> _fetchFrom(String base) async {
    final http.Response resp;
    try {
      resp = await _client
          .get(Uri.parse(_indexUrlFor(base)), headers: const <String, String>{
        'Accept': 'application/json',
      }).timeout(timeout);
    } on TimeoutException {
      throw _FetchFailure(message: tr('连接资源站超时'));
    } catch (_) {
      throw _FetchFailure(message: tr('无法连接资源站'));
    }
    if (resp.statusCode != 200) {
      throw _FetchFailure(
        message: tr('资源站暂时不可用，请稍后重试'),
        statusCode: resp.statusCode,
        retryAfter: parseRetryAfter(resp.headers['retry-after']),
      );
    }
    final body = utf8.decode(resp.bodyBytes, allowMalformed: true);
    Object? decoded;
    try {
      decoded = jsonDecode(body);
    } on FormatException {
      throw _FetchFailure(message: tr('资源格式异常'));
    }
    if (decoded is! Map) throw _FetchFailure(message: tr('资源格式异常'));
    final files = decoded['files'];
    if (files is! List) throw _FetchFailure(message: tr('暂无可下载资源'));
    final result = files
        .whereType<Map>()
        .map((e) => QuizRemoteFile.fromJson(Map<String, dynamic>.from(e)))
        .where((f) => f.file.isNotEmpty && f.title.isNotEmpty)
        .toList(growable: false);
    if (result.isEmpty) throw _FetchFailure(message: tr('暂无可下载资源'));
    return result;
  }

  void dispose() => _client.close();
}

/// 索引离线缓存：失败时仍可展示上次拉取的列表。
class QuizIndexCache {
  QuizIndexCache({DateTime Function()? now}) : _now = now ?? DateTime.now;

  static const String storageKey = 'quiz_remote_index_cache';
  static const Duration maxAge = Duration(hours: 24);

  final DateTime Function() _now;

  Future<List<QuizRemoteFile>?> read() async {
    final map = await LocalStore.readMap(storageKey);
    if (map == null) return null;
    final ts = (map['at'] as num?)?.toInt();
    if (ts == null) return null;
    final age = _now().difference(DateTime.fromMillisecondsSinceEpoch(ts));
    if (age < Duration.zero || age > maxAge) return null;
    final raw = map['files'];
    if (raw is! List) return null;
    return raw
        .whereType<Map>()
        .map((e) => QuizRemoteFile.fromJson(Map<String, dynamic>.from(e)))
        .where((f) => f.file.isNotEmpty)
        .toList(growable: false);
  }

  Future<void> save(List<QuizRemoteFile> files) => LocalStore.writeMap(
        storageKey,
        <String, dynamic>{
          'at': _now().millisecondsSinceEpoch,
          'files': files.map((f) => f.toJson()).toList(),
        },
      );
}
