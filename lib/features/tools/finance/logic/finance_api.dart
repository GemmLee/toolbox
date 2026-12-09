import 'dart:convert';

import 'package:http/http.dart' as http;

import '../../../../core/storage/local_store.dart';
import 'finance_breadth_seed.dart';
import 'finance_models.dart';

/// 按市场交易时段的更新时间窗：早盘 / 午盘前后各留一点缓冲。
/// 非交易时段（含节假日与周末）App 只读缓存，手动刷新才强制联网。
/// 美股与伦敦金按各自开盘时间，伦敦金近乎全天允许更新。
class FinanceTradingClock {
  FinanceTradingClock._();

  /// 保留旧签名，默认按 A 股窗口（兼容既有调用与测试）。
  static bool inUpdateWindow([
    DateTime? now,
    FinanceSession session = FinanceSession.aShare,
  ]) {
    final time = now ?? DateTime.now();
    if (session.isAlways) return true;
    if (session == FinanceSession.us) {
      // 美东夏令时 21:30 / 冬令时 22:30 开盘，到次日 05:00；含周末的周六凌晨。
      final minutes = time.hour * 60 + time.minute;
      return minutes >= 21 * 60 + 15 || minutes <= 5 * 60 + 15;
    }
    if (time.weekday > 5) return false;
    final minutes = time.hour * 60 + time.minute;
    if (session == FinanceSession.hk) {
      return (minutes >= 9 * 60 + 15 && minutes <= 12 * 60 + 10) ||
          (minutes >= 12 * 60 + 55 && minutes <= 16 * 60 + 15);
    }
    return (minutes >= 9 * 60 + 15 && minutes <= 11 * 60 + 35) ||
        (minutes >= 12 * 60 + 55 && minutes <= 15 * 60 + 35);
  }

  /// 是否是需要记录当日快照的 A 股交易日（含盘后，排除周末）。
  static bool isTradingDay(DateTime now) => now.weekday <= 5 && now.hour >= 9;

  /// 一组标的里只要有一个处于更新窗口，就允许这批行情联网。
  static bool anyInWindow(
    Iterable<FinanceSession> sessions, [
    DateTime? now,
  ]) {
    final time = now ?? DateTime.now();
    return sessions.any((session) => inUpdateWindow(time, session));
  }
}

/// 东方财富公开行情接口：免密钥、HTTPS、JSON。
///
/// 同一时刻打开三页会并发发出多个请求，容易被上游限流后返回空响应，
/// 因此所有请求在这里串行排队，并依次尝试多个 CDN 节点；失败才退回缓存。
/// 缓存只存数据与时点，不存假行情。
class FinanceDataSource {
  FinanceDataSource(
      {http.Client? client, this.timeout = const Duration(seconds: 7)})
      : _client = client ?? http.Client();

  final http.Client _client;
  final Duration timeout;

  static const String _quotePath = '/api/qt/ulist.np/get';
  static const String _listPath = '/api/qt/clist/get';
  static const String _historyPath = '/api/qt/stock/kline/get';
  static const String _trendPath = '/api/qt/stock/trends2/get';

  /// 东方财富的编号节点与主讲同一份实时行情，任一节点失败可换下一个。
  static const List<String> _quoteHosts = <String>[
    'push2.eastmoney.com',
    '82.push2.eastmoney.com',
    '48.push2.eastmoney.com',
  ];
  static const List<String> _historyHosts = <String>[
    'push2his.eastmoney.com',
    '63.push2his.eastmoney.com',
  ];

  Future<void> _tail = Future<void>.value();

  /// 全局串行：避免三页同时取数触发上游限流。
  Future<http.Response> _get(
    String path,
    Map<String, String> params, {
    bool history = false,
  }) {
    final task = _tail.then(
      (_) => _getSerial(path, params, history: history),
    );
    _tail = task.then((_) {}, onError: (Object _) {});
    return task;
  }

  Future<http.Response> _getSerial(
    String path,
    Map<String, String> params, {
    required bool history,
  }) async {
    // 逗号 / 冒号 / 加号在东方财富接口里必须原样发送，urlencode 会被拒。
    final query =
        params.entries.map((entry) => '${entry.key}=${entry.value}').join('&');
    final hosts = history ? _historyHosts : _quoteHosts;
    Object? lastError;
    for (final host in hosts) {
      try {
        final uri = Uri.parse('https://$host$path?$query');
        final response = await _client.get(
          uri,
          headers: <String, String>{
            'User-Agent': 'Mozilla/5.0',
            'Accept': 'application/json',
            'Referer': 'https://quote.eastmoney.com/',
          },
        ).timeout(timeout);
        if (response.statusCode != 200) {
          lastError = StateError('行情接口返回 ${response.statusCode}');
        } else {
          return response;
        }
      } catch (e) {
        lastError = e;
      }
      await Future<void>.delayed(const Duration(milliseconds: 120));
    }
    throw lastError ?? StateError('行情接口不可用');
  }

  /// 备用公开源：腾讯行情，东方财富节点整体不可达时顶上（A 股指数）。
  Future<http.Response> _getUrl(String url, {bool gbk = false}) {
    final task = _tail.then(
      (_) => _client.get(
        Uri.parse(url),
        headers: <String, String>{
          'User-Agent': 'Mozilla/5.0',
          'Accept': gbk ? 'text/plain' : 'application/json',
        },
      ).timeout(timeout),
    );
    _tail = task.then((_) {}, onError: (Object _) {});
    return task;
  }

  static String? _tencentCode(String secid) {
    final parts = secid.split('.');
    if (parts.length != 2) return null;
    if (parts.first == '1') return 'sh${parts.last}';
    if (parts.first == '0') {
      return parts.last.startsWith('899')
          ? 'bj${parts.last}'
          : 'sz${parts.last}';
    }
    return null;
  }

  DateTime? _tencentTime(String raw) {
    if (raw.length < 14) return null;
    final year = int.tryParse(raw.substring(0, 4));
    final month = int.tryParse(raw.substring(4, 6));
    final day = int.tryParse(raw.substring(6, 8));
    final hour = int.tryParse(raw.substring(8, 10));
    final minute = int.tryParse(raw.substring(10, 12));
    if (year == null ||
        month == null ||
        day == null ||
        hour == null ||
        minute == null) {
      return null;
    }
    return DateTime(year, month, day, hour, minute);
  }

  Future<List<FinanceQuote>> _tencentQuotes(
    List<FinanceInstrument> instruments,
  ) async {
    final byCode = <String, FinanceInstrument>{};
    for (final item in instruments) {
      final code = _tencentCode(item.secid);
      if (code != null) byCode[code] = item;
    }
    if (byCode.isEmpty) return const <FinanceQuote>[];
    final response = await _getUrl(
      'https://qt.gtimg.cn/q=${byCode.keys.join(',')}',
      gbk: true,
    );
    if (response.statusCode != 200) {
      throw StateError('备用行情接口返回 ${response.statusCode}');
    }
    // 腾讯返回 GBK，但这里只用 ASCII 的数字与代码字段，中文名由本地指标提供。
    final text = latin1.decode(response.bodyBytes);
    final result = <FinanceQuote>[];
    for (final match
        in RegExp(r'v_([a-z]{2}\d{6})="([^"]*)"').allMatches(text)) {
      final instrument = byCode[match.group(1)];
      if (instrument == null) continue;
      final parts = match.group(2)!.split('~');
      if (parts.length < 38) continue;
      result.add(
        FinanceQuote(
          code: parts[2],
          name: instrument.name,
          market: int.tryParse(instrument.secid.split('.').first) ?? 1,
          price: _number(parts[3]),
          change: _number(parts[31]),
          changePercent: _number(parts[32]),
          turnover: _number(parts[37]) * 1e4,
          updatedMs: _tencentTime(parts[30])?.millisecondsSinceEpoch ?? 0,
          // 腾讯快照：parts[4] 昨收、parts[5] 今开，用于分时零轴。
          prevClose: parts.length > 4 ? _number(parts[4]) : 0,
          openPrice: parts.length > 5 ? _number(parts[5]) : 0,
        ),
      );
    }
    return result;
  }

  Map<String, dynamic> _decode(http.Response response) {
    final decoded = jsonDecode(
      utf8.decode(response.bodyBytes, allowMalformed: true),
    );
    if (decoded is! Map<String, dynamic>) {
      throw const FormatException('行情接口返回格式异常');
    }
    return decoded;
  }

  List<dynamic> _diff(Map<String, dynamic> json) {
    final data = json['data'];
    if (data is! Map<String, dynamic>) return const <dynamic>[];
    final diff = data['diff'];
    if (diff is List) return diff;
    if (diff is Map<String, dynamic>) return <dynamic>[diff];
    return const <dynamic>[];
  }

  /// 分批取行情：单批失败只影响该批，不会让整页变成空白。
  Future<List<FinanceQuote>> quotes(List<FinanceInstrument> instruments) async {
    final result = <FinanceQuote>[];
    Object? lastError;
    const chunkSize = 6;
    for (var start = 0; start < instruments.length; start += chunkSize) {
      final end = (start + chunkSize).clamp(0, instruments.length);
      try {
        result.addAll(await _quotesChunk(instruments.sublist(start, end)));
      } catch (e) {
        lastError = e;
      }
      if (end < instruments.length) {
        await Future<void>.delayed(const Duration(milliseconds: 150));
      }
    }
    // 东方财富节点全挂或漏项时，用腾讯免费行情补 A 股指数。
    final covered = <String>{
      for (final quote in result)
        quote.code.startsWith('899')
            ? 'bj${quote.code}'
            : '${quote.market == 1 ? 'sh' : 'sz'}${quote.code}',
    };
    final missing = instruments
        .where((item) => _tencentCode(item.secid) != null)
        .where((item) => !covered.contains(_tencentCode(item.secid)))
        .toList();
    if (missing.isNotEmpty) {
      try {
        result.addAll(await _tencentQuotes(missing));
      } catch (_) {
        // 备用源也失败时沿用已有结果，由仓库层决定退回缓存。
      }
    }
    if (result.isEmpty && lastError != null) throw lastError;
    return result;
  }

  Future<List<FinanceQuote>> _quotesChunk(
    List<FinanceInstrument> instruments,
  ) async {
    if (instruments.isEmpty) return const <FinanceQuote>[];
    final response = await _get(_quotePath, <String, String>{
      'fltt': '2',
      'secids': instruments.map((i) => i.secid).join(','),
      // f124 是行情时间戳（秒）；f86 在此接口不是时间，别用它当数据日期。
      'fields': 'f2,f3,f4,f6,f12,f13,f14,f17,f18,f60,f124',
    });
    final rows = _diff(_decode(response));
    final byKey = <String, FinanceInstrument>{
      for (final item in instruments)
        '${item.secid.split('.').last}-${item.secid.split('.').first}': item,
    };
    final result = <FinanceQuote>[];
    for (final row in rows) {
      if (row is! Map<String, dynamic>) continue;
      final code = row['f12']?.toString() ?? '';
      final market = _marketOf(row['f13']);
      final key = '$code-$market';
      final name = byKey[key]?.name ?? row['f14']?.toString() ?? code;
      result.add(
        FinanceQuote(
          code: code,
          name: name,
          market: market,
          price: _number(row['f2']),
          change: _number(row['f4']),
          changePercent: _number(row['f3']),
          turnover: _number(row['f6']),
          updatedMs: _epochMs(row['f124']),
          // f60 / f18 昨收，f17 今开；分时零轴优先昨收。
          prevClose: _number(row['f60']) > 0
              ? _number(row['f60'])
              : _number(row['f18']),
          openPrice: _number(row['f17']),
        ),
      );
    }
    return result;
  }

  int _marketOf(dynamic value) =>
      value is num ? value.toInt() : int.tryParse(value?.toString() ?? '') ?? 1;

  /// 行业板块：f104 上涨家数、f105 下跌家数、f62 主力净流入、f6 成交额。
  Future<List<FinanceIndustry>> industries() async {
    final response = await _get(_listPath, <String, String>{
      'pn': '1',
      'pz': '100',
      'po': '1',
      'np': '1',
      'fltt': '2',
      'invt': '2',
      'fid': 'f3',
      'fs': 'm:90+t:2',
      'fields': 'f12,f14,f3,f6,f62,f104,f105',
    });
    final rows = _diff(_decode(response));
    final result = <FinanceIndustry>[];
    for (final row in rows) {
      if (row is! Map<String, dynamic>) continue;
      result.add(
        FinanceIndustry(
          name: row['f14']?.toString() ?? '',
          changePercent: _number(row['f3']),
          upCount:
              (row['f104'] as num?)?.toInt() ?? _number(row['f104']).toInt(),
          downCount:
              (row['f105'] as num?)?.toInt() ?? _number(row['f105']).toInt(),
          mainFlow: _number(row['f62']),
          turnover: _number(row['f6']),
        ),
      );
    }
    return result;
  }

  /// 宽基 / 热门 ETF 主力净流入（元），按净流入降序。
  Future<List<FinanceEtfFlow>> etfFlows() async {
    final response = await _get(_listPath, <String, String>{
      'pn': '1',
      'pz': '200',
      'po': '1',
      'np': '1',
      'fltt': '2',
      'invt': '2',
      'fid': 'f62',
      'fs': 'b:MK0021,b:MK0022,b:MK0023,b:MK0024',
      'fields': 'f12,f14,f2,f3,f62',
    });
    final rows = _diff(_decode(response));
    final all = <FinanceEtfFlow>[];
    for (final row in rows) {
      if (row is! Map<String, dynamic>) continue;
      all.add(
        FinanceEtfFlow(
          code: row['f12']?.toString() ?? '',
          name: row['f14']?.toString() ?? '',
          price: _number(row['f2']),
          changePercent: _number(row['f3']),
          mainNet: _number(row['f62']),
        ),
      );
    }
    // 宽基 + 科创 / 创业 / 红利主题，按主力净额排序展示。
    const broad = <String>{
      '510300',
      '510050',
      '510500',
      '512100',
      '159915',
      '159338',
      '588000',
      '588220',
      '588200',
      '159949',
      '515080',
      '510880',
      '512890',
      '515450',
      '563020',
      '518880',
      '512880',
    };
    final preferred = all.where((e) => broad.contains(e.code)).toList();
    return (preferred.isNotEmpty ? preferred : all).take(14).toList();
  }

  /// 全市场涨跌家数。
  ///
  /// 注意：指数快照的 f104/f105/f106 是「看涨/看跌/盘整」投票，
  /// 实测长期返回 0/0/100，不能当涨跌家数；行业板块又有重叠，汇总会重复计算。
  /// 这里改用公开涨跌分布接口，失败时回退东方财富全市场列表分页统计。
  Future<FinanceBreadth> marketBreadth() async {
    try {
      return await _changedistBreadth();
    } catch (_) {
      return _clistBreadth();
    }
  }

  Future<FinanceBreadth> _changedistBreadth() async {
    final response = await _getUrl('https://api.ashareapi.com/v1/changedist');
    if (response.statusCode != 200) {
      throw StateError('涨跌分布接口返回 ${response.statusCode}');
    }
    final json = jsonDecode(
      utf8.decode(response.bodyBytes, allowMalformed: true),
    );
    if (json is! Map<String, dynamic> || json['ok'] != true) {
      throw const FormatException('涨跌分布接口返回格式异常');
    }
    final structured = json['structured'];
    if (structured is! List || structured.isEmpty) {
      throw const FormatException('涨跌分布接口没有数据');
    }
    final row = structured.first;
    if (row is! Map<String, dynamic>) {
      throw const FormatException('涨跌分布接口数据结构异常');
    }
    final up = int.tryParse('${row['上涨'] ?? ''}') ?? 0;
    final down = int.tryParse('${row['下跌'] ?? ''}') ?? 0;
    final flat = int.tryParse('${row['平盘'] ?? ''}') ?? 0;
    if (up + down + flat <= 0) throw StateError('涨跌分布接口未返回家数');
    return FinanceBreadth(up: up, down: down, flat: flat);
  }

  Future<FinanceBreadth> _clistBreadth() async {
    const fs = 'm:0+t:6,m:0+t:80,m:1+t:2,m:1+t:23,m:0+t:81+s:2048';
    var page = 1;
    var total = 0;
    var up = 0;
    var down = 0;
    var flat = 0;
    // clist 单页最多 100 条；串行请求，避免触发上游限流。
    while (true) {
      final response = await _get(_listPath, <String, String>{
        'pn': '$page',
        'pz': '100',
        'po': '1',
        'np': '1',
        'fltt': '2',
        'invt': '2',
        'fid': 'f3',
        'fs': fs,
        'fields': 'f3',
      });
      final data = _decode(response)['data'];
      if (data is! Map<String, dynamic>) break;
      total = (data['total'] as num?)?.toInt() ?? 0;
      final rows = data['diff'];
      if (rows is! List || rows.isEmpty) break;
      for (final row in rows) {
        final change = row is Map<String, dynamic> ? _number(row['f3']) : 0;
        if (change > 0) {
          up++;
        } else if (change < 0) {
          down++;
        } else {
          flat++;
        }
      }
      if (page * 100 >= total || total <= 0 || page >= 80) break;
      page++;
      await Future<void>.delayed(const Duration(milliseconds: 80));
    }
    if (up + down + flat <= 0) throw StateError('涨跌家数接口未返回数据');
    return FinanceBreadth(up: up, down: down, flat: flat);
  }

  /// 单只 ETF 的主力净流入历史（元），kline 第一列为日期、第二列为主力净额。
  Future<List<FinanceHistoryPoint>> etfFlowHistory(
    String secid, {
    int limit = 60,
  }) async {
    final response = await _get(
      '/api/qt/stock/fflow/daykline/get',
      <String, String>{
        'lmt': '$limit',
        'klt': '101',
        'secid': secid,
        'fields1': 'f1,f2,f3,f7',
        'fields2': 'f51,f52,f53,f54,f55,f56,f57,f58,f59,f60,f61,f62,f63',
      },
      history: true,
    );
    final json = _decode(response);
    final data = json['data'];
    if (data is! Map<String, dynamic>) return const <FinanceHistoryPoint>[];
    final lines = data['klines'];
    if (lines is! List) return const <FinanceHistoryPoint>[];
    final result = <FinanceHistoryPoint>[];
    for (final line in lines) {
      final parts = line?.toString().split(',') ?? const <String>[];
      if (parts.length < 2) continue;
      result.add(
        FinanceHistoryPoint(
          date: parts[0],
          close: _number(parts[1]),
        ),
      );
    }
    return result;
  }

  /// K 线。klt=101 日线 / 102 周线 / 103 月线，fqt=1 前复权。
  /// fields2 同时取开高低收、成交量与成交额（f57）。
  Future<List<FinanceHistoryPoint>> history(
    String secid, {
    int limit = 250,
    int klt = 101,
  }) async {
    try {
      final response = await _get(
        _historyPath,
        <String, String>{
          'secid': secid,
          'klt': '$klt',
          'fqt': '1',
          'lmt': '$limit',
          'end': '20500101',
          'fields1': 'f1,f2,f3',
          'fields2': 'f51,f52,f53,f54,f55,f56,f57',
        },
        history: true,
      );
      final json = _decode(response);
      final data = json['data'];
      if (data is Map<String, dynamic>) {
        final lines = data['klines'];
        if (lines is List) {
          final parsed = _parseKlines(lines);
          if (parsed.isNotEmpty) return parsed;
        }
      }
    } catch (_) {
      // 落到备用源。
    }
    final code = _tencentCode(secid);
    if (code == null || klt != 101) return const <FinanceHistoryPoint>[];
    return _tencentHistory(code, limit);
  }

  /// 腾讯前复权日线：[date, open, close, high, low, volume]。
  Future<List<FinanceHistoryPoint>> _tencentHistory(
    String code,
    int limit,
  ) async {
    final response = await _getUrl(
      'https://web.ifzq.gtimg.cn/appstock/app/fqkline/get?'
      'param=$code,day,,,$limit,qfq',
    );
    if (response.statusCode != 200) {
      throw StateError('备用历史接口返回 ${response.statusCode}');
    }
    final decoded = jsonDecode(
      utf8.decode(response.bodyBytes, allowMalformed: true),
    );
    if (decoded is! Map<String, dynamic>) return const <FinanceHistoryPoint>[];
    final data = decoded['data'];
    if (data is! Map<String, dynamic>) return const <FinanceHistoryPoint>[];
    final node = data[code];
    if (node is! Map<String, dynamic>) return const <FinanceHistoryPoint>[];
    final lines = node['qfqday'] ?? node['day'];
    if (lines is! List) return const <FinanceHistoryPoint>[];
    final result = <FinanceHistoryPoint>[];
    for (final line in lines) {
      if (line is! List || line.length < 5) continue;
      result.add(
        FinanceHistoryPoint(
          date: line[0].toString(),
          open: _number(line[1]),
          close: _number(line[2]),
          high: _number(line[3]),
          low: _number(line[4]),
          volume: line.length > 5 ? _number(line[5]) : 0,
        ),
      );
    }
    return result;
  }

  List<FinanceHistoryPoint> _parseKlines(List<dynamic> lines) {
    final result = <FinanceHistoryPoint>[];
    for (final line in lines) {
      final parts = line?.toString().split(',') ?? const <String>[];
      if (parts.length < 3) continue;
      result.add(
        FinanceHistoryPoint(
          date: parts[0],
          open: _number(parts[1]),
          close: _number(parts[2]),
          high: parts.length > 3 ? _number(parts[3]) : _number(parts[2]),
          low: parts.length > 4 ? _number(parts[4]) : _number(parts[2]),
          volume: parts.length > 5 ? _number(parts[5]) : 0,
          amount: parts.length > 6 ? _number(parts[6]) : 0,
        ),
      );
    }
    return result;
  }

  /// 分时：每分钟一条，time / price / avg / volume / amount。
  Future<List<FinanceTrendPoint>> trends(String secid) async {
    final response = await _get(
      _trendPath,
      <String, String>{
        'secid': secid,
        'fields1': 'f1,f2,f3,f7',
        'fields2': 'f51,f52,f53,f54,f55,f56,f57,f58',
        'iscr': '0',
        'ndays': '1',
      },
      history: true,
    );
    final json = _decode(response);
    final data = json['data'];
    if (data is! Map<String, dynamic>) return const <FinanceTrendPoint>[];
    final lines = data['trends'];
    if (lines is! List) return const <FinanceTrendPoint>[];
    final result = <FinanceTrendPoint>[];
    for (final line in lines) {
      final parts = line?.toString().split(',') ?? const <String>[];
      if (parts.length < 3) continue;
      // trends2 的 fields2=f51..f58：时间, 开盘, 最新价, 高, 低, 量, 额, 均价。
      // 旧实现误把开盘价当现价、最新价当均价；均价为 0 时回退到现价。
      final price = _number(parts[2]);
      final average = parts.length > 7 ? _number(parts[7]) : 0.0;
      result.add(
        FinanceTrendPoint(
          time: parts[0],
          price: price,
          average: average > 0 ? average : price,
          volume: parts.length > 5 ? _number(parts[5]) : 0,
        ),
      );
    }
    return result;
  }

  /// 沪深两市历史成交额：上证指数 + 深证综指（0.399106）按日相加。
  Future<List<FinanceHistoryPoint>> marketTurnover(int days) async {
    final sh = await history('1.000001', limit: days);
    final sz = await history('0.399106', limit: days);
    final bj = await history('0.899050', limit: days);
    if (sh.isEmpty || sz.isEmpty || sh.every((point) => point.amount <= 0)) {
      throw StateError('两市成交额接口未返回金额');
    }
    final byDate = <String, double>{
      for (final point in sz) point.date: point.amount,
    };
    final bjByDate = <String, double>{
      for (final point in bj) point.date: point.amount,
    };
    return sh.where((point) => byDate.containsKey(point.date)).map((point) {
      final total = point.amount +
          (byDate[point.date] ?? 0) +
          (bjByDate[point.date] ?? 0);
      return FinanceHistoryPoint(date: point.date, close: total, amount: total);
    }).toList();
  }

  /// 东方财富 f86 是秒级 Unix 时间戳；腾讯备用源已是毫秒。
  /// 统一归一到毫秒，十年内的值按秒处理，避免日期标签显示 1970 年或 "--"。
  static int _epochMs(dynamic value) {
    final raw = _number(value);
    if (raw <= 0) return 0;
    if (raw < 1e11) return (raw * 1000).toInt();
    return raw.toInt();
  }

  static double _number(dynamic value) {
    if (value is num) return value.toDouble();
    if (value == null || value == '-') return 0;
    return double.tryParse(value.toString()) ?? 0;
  }
}

/// 网络优先、缓存兜底的仓库层。缓存只存数据与时点，不存假行情。
class FinanceRepository {
  FinanceRepository({
    FinanceDataSource? source,
    this.maxCacheAge = const Duration(minutes: 30),
    DateTime Function()? now,
  })  : _source = source ?? FinanceDataSource(),
        _now = now ?? DateTime.now;

  final FinanceDataSource _source;
  final DateTime Function() _now;
  final Duration maxCacheAge;

  static const String _quoteKey = 'finance_cache_quotes_v1';
  static const String _marketQuoteKey = 'finance_cache_market_quotes_v1';
  static const String _industryKey = 'finance_cache_industries_v1';
  static const String _etfKey = 'finance_cache_etfs_v1';
  // v3：缓存统一存一份足够长的日线，调用方按 limit 裁尾。
  // v2 的短缓存（图表页 limit:120）会让回测切换区间时始终只有 120 条。
  static const String _historyPrefix = 'finance_cache_history_v3_';
  static const String _trendPrefix = 'finance_cache_trends_v1_';
  static const String _turnoverKey = 'finance_cache_turnover_v1';
  static const String _breadthKey = 'finance_cache_breadth_v1';
  static const String _breadthHistoryKey = 'finance_breadth_history_v1';
  static const String _etfFlowPrefix = 'finance_cache_etf_flow_v1_';

  /// 按市场分组取行情：A 股、港股、美股与商品各有自己的交易时段，
  /// 不能用「任一个在窗口」就把整批当成实时。每组独立缓存、独立判断
  /// 更新窗口与数据日期，最后按入参顺序合并。
  Future<FinanceResult<FinanceQuote>> quotes(
    List<FinanceInstrument> instruments, {
    bool force = false,
  }) async {
    if (instruments.isEmpty) {
      return const FinanceResult<FinanceQuote>(data: <FinanceQuote>[]);
    }
    final groups = <FinanceSession, List<FinanceInstrument>>{};
    for (final item in instruments) {
      groups.putIfAbsent(item.session, () => <FinanceInstrument>[]).add(item);
    }
    final merged = <FinanceQuote>[];
    DateTime? asOf;
    DateTime? updatedAt;
    String? error;
    var anyFresh = false;
    for (final entry in groups.entries) {
      final result = await _load<FinanceQuote>(
        key: '${_quoteKey}_${entry.key.name}',
        fetch: () => _source.quotes(entry.value),
        parse: (json) => FinanceQuote.fromJson(json),
        encode: (value) => value.toJson(),
        asOfOf: _quoteTime,
        force: force,
        refreshOnNewDay: true,
        sessions: <FinanceSession>{entry.key},
      );
      merged.addAll(result.data);
      if (!result.stale) anyFresh = true;
      error ??= result.error;
      final resultAsOf = result.asOf;
      if (resultAsOf != null && (asOf == null || resultAsOf.isAfter(asOf))) {
        asOf = resultAsOf;
      }
      final resultUpdated = result.updatedAt;
      if (resultUpdated != null &&
          (updatedAt == null || resultUpdated.isAfter(updatedAt))) {
        updatedAt = resultUpdated;
      }
    }
    // 按入参顺序输出，指数页按 secid 后缀（接口 code）查找卡片。
    final byCode = <String, FinanceQuote>{
      for (final quote in merged) quote.code: quote,
    };
    final ordered = <FinanceQuote>[];
    for (final item in instruments) {
      final code = item.secid.split('.').last;
      final quote = byCode.remove(code);
      if (quote != null) ordered.add(quote);
    }
    ordered.addAll(byCode.values);
    return FinanceResult<FinanceQuote>(
      data: ordered,
      stale: !anyFresh,
      updatedAt: updatedAt,
      asOf: asOf,
      error: error,
    );
  }

  /// 两市成交额用的独立缓存，避免与指数页共用 key 时互相覆盖。
  Future<FinanceResult<FinanceQuote>> marketQuotes({bool force = false}) =>
      _load(
        key: _marketQuoteKey,
        fetch: () => _source.quotes(const <FinanceInstrument>[
          FinanceInstrument(
              id: 'sh', name: '上证指数', secid: '1.000001', group: ''),
          FinanceInstrument(
              id: 'sz综指', name: '深证综指', secid: '0.399106', group: ''),
          FinanceInstrument(
              id: 'bj', name: '北证50', secid: '0.899050', group: ''),
        ]),
        parse: (json) => FinanceQuote.fromJson(json),
        encode: (value) => value.toJson(),
        asOfOf: _quoteTime,
        force: force,
        sessions: const <FinanceSession>{
          FinanceSession.aShare,
        },
      );

  Future<FinanceResult<FinanceIndustry>> industries({bool force = false}) =>
      _load(
        key: _industryKey,
        fetch: _source.industries,
        parse: (json) => FinanceIndustry.fromJson(json),
        encode: (value) => value.toJson(),
        force: force,
      );

  Future<FinanceResult<FinanceEtfFlow>> etfs({bool force = false}) => _load(
        key: _etfKey,
        fetch: _source.etfFlows,
        parse: (json) => FinanceEtfFlow.fromJson(json),
        encode: (value) => value.toJson(),
        force: force,
      );

  Future<FinanceResult<FinanceBreadth>> breadth({bool force = false}) async {
    final result = await _load<FinanceBreadth>(
      key: _breadthKey,
      fetch: () async => <FinanceBreadth>[await _source.marketBreadth()],
      parse: (json) => FinanceBreadth.fromJson(json),
      encode: (value) => value.toJson(),
      force: force,
    );
    // 只在真实 A 股交易日写入本地快照。休息日强制刷新拿到的是上一交易日数据，
    // 不能覆盖成「今天」的历史点。
    if (result.hasData && !result.stale) {
      await _recordBreadth(result.data.first);
    }
    return result;
  }

  /// 历史 = 内置交易日数据 + 本地逐日快照，同一天以本地快照为准。
  /// 只读本地，避免为「上涨家数历史」反复打接口。
  Future<FinanceResult<FinanceBreadthPoint>> breadthHistory() async {
    final cached = await _read<FinanceBreadthPoint>(
      _breadthHistoryKey,
      (json) => FinanceBreadthPoint.fromJson(json),
    );
    final local = cached?.data ?? const <FinanceBreadthPoint>[];
    final merged = _mergeBreadthHistory(local);
    // 内容有变化就写回：除了新增交易日，还要清理老版本遗留的同日多条/时间戳格式。
    var changed = local.isEmpty || merged.length != local.length;
    if (!changed) {
      for (var i = 0; i < merged.length; i++) {
        final a = local[i];
        final b = merged[i];
        if (a.date != b.date ||
            a.up != b.up ||
            a.down != b.down ||
            a.flat != b.flat) {
          changed = true;
          break;
        }
      }
    }
    if (changed) {
      await _save(
        _breadthHistoryKey,
        merged.map((point) => point.toJson()).toList(growable: false),
        merged.isEmpty ? null : dateOfPoint(merged.last.date),
      );
    }
    return FinanceResult<FinanceBreadthPoint>(
      data: merged,
      updatedAt: cached?.updatedAt,
      asOf: cached?.asOf ??
          (merged.isEmpty ? null : dateOfPoint(merged.last.date)),
    );
  }

  /// 历史快照按交易日归一：同一天只留一条，后写入的覆盖先写入的。
  ///
  /// 老版本曾把带时间戳的日期写进历史，直接按完整字符串去重会漏掉同日记录，
  /// 所以这里统一取日期前 10 位（YYYY-MM-DD）作为 key，并把归一后的日期
  /// 写回点里，顺手清理历史脏数据。
  static List<FinanceBreadthPoint> _mergeBreadthHistory(
    Iterable<FinanceBreadthPoint> local,
  ) {
    FinanceBreadthPoint normalize(FinanceBreadthPoint point) {
      final day =
          point.date.length >= 10 ? point.date.substring(0, 10) : point.date;
      if (day == point.date) return point;
      return FinanceBreadthPoint(
        date: day,
        up: point.up,
        down: point.down,
        flat: point.flat,
      );
    }

    final byDate = <String, FinanceBreadthPoint>{
      for (final point in kSeedBreadthHistory)
        normalize(point).date: normalize(point),
    };
    for (final point in local) {
      final normalized = normalize(point);
      if (normalized.date.isNotEmpty) byDate[normalized.date] = normalized;
    }
    final points = byDate.values.toList(growable: false)
      ..sort((a, b) => a.date.compareTo(b.date));
    // 只保留最近 60 个 A 股交易日，避免历史图无限变长。
    const max = 60;
    return points.length > max ? points.sublist(points.length - max) : points;
  }

  /// 内置区间用真实交易日历精确判断；之后用上证日线核对，
  /// 只有确实产生当日 K 线（或取数失败时按工作日兜底）才落历史快照。
  Future<bool> _isTradingDate(DateTime now) async {
    final date = _dateString(now);
    if (date.compareTo(kSeedBreadthFirstDate) >= 0 &&
        date.compareTo(kSeedBreadthLastDate) <= 0) {
      return kSeedBreadthDates.contains(date);
    }
    if (!FinanceTradingClock.isTradingDay(now)) return false;
    try {
      // 必须 force：日线缓存常停在上一交易日，非 force 读缓存会误判今天非交易日，
      // 导致 seed 区间之后的当日快照写不进去、历史看起来「不再更新」。
      final sh = await history('1.000001', limit: 5, force: true);
      if (sh.hasData && sh.data.isNotEmpty) {
        // 日线的 asOf / 最后一根 K 日期为 latest 交易日；盘中 force 拿到当日 K
        // 才算交易日。缓存 stale 时不能据此否定工作日。
        if (!sh.stale) {
          return sh.data.any((point) => point.date == date);
        }
      }
    } catch (_) {
      // 日线取不到时沿用工作日兜底。
    }
    return true;
  }

  static String _dateString(DateTime date) =>
      '${date.year}-${date.month.toString().padLeft(2, '0')}-'
      '${date.day.toString().padLeft(2, '0')}';

  Future<void> _recordBreadth(FinanceBreadth breadth) async {
    try {
      final now = _now();
      if (!await _isTradingDate(now)) return;
      final date = _dateString(now);
      final cached = await _read<FinanceBreadthPoint>(
        _breadthHistoryKey,
        (json) => FinanceBreadthPoint.fromJson(json),
      );
      final points = _mergeBreadthHistory(<FinanceBreadthPoint>[
        ...?cached?.data,
        FinanceBreadthPoint(
          date: date,
          up: breadth.up,
          down: breadth.down,
          flat: breadth.flat,
        ),
      ]);
      await _save(
        _breadthHistoryKey,
        points.map((point) => point.toJson()).toList(growable: false),
        dateOfPoint(points.last.date),
      );
    } catch (_) {
      // 快照写失败不影响本次展示。
    }
  }

  /// 历史日线。缓存统一存一份足够长的序列（[kCacheHistoryDays]），
  /// 各页面按自己的 [limit] 裁尾返回，避免不同 limit 共用缓存 key 时
  /// 短序列覆盖长序列，导致回测切换区间不生效。
  static const int kCacheHistoryDays = 5000;

  Future<FinanceResult<FinanceHistoryPoint>> history(
    String secid, {
    int limit = 250,
    int klt = 101,
    bool force = false,
  }) async {
    // 周K/月K 用不到 5000 条，按 limit 取即可，缓存 key 仍按 klt 区分。
    final fetchLimit = klt == 101 ? kCacheHistoryDays : limit;
    final result = await _load(
      key: '$_historyPrefix${klt}_$secid',
      fetch: () => _source.history(secid, limit: fetchLimit, klt: klt),
      parse: (json) => FinanceHistoryPoint.fromJson(json),
      encode: (value) => value.toJson(),
      asOfOf: (list) => dateOfPoint(list.last.date),
      force: force,
      refreshOnNewDay: true,
      sessions: <FinanceSession>{sessionOfSecid(secid)},
    );
    if (result.data.length <= limit) return result;
    return FinanceResult<FinanceHistoryPoint>(
      data: result.data.sublist(result.data.length - limit),
      stale: result.stale,
      updatedAt: result.updatedAt,
      asOf: result.asOf,
      error: result.error,
    );
  }

  Future<FinanceResult<FinanceTrendPoint>> trends(
    String secid, {
    bool force = false,
  }) =>
      _load(
        key: '$_trendPrefix$secid',
        fetch: () => _source.trends(secid),
        parse: (json) => FinanceTrendPoint.fromJson(json),
        encode: (value) => value.toJson(),
        asOfOf: _trendTime,
        force: force,
        refreshOnNewDay: true,
        sessions: <FinanceSession>{sessionOfSecid(secid)},
      );

  /// 分时接口的时间形如「2026-12-07 09:30」，取日期作为数据日期。
  static DateTime? _trendTime(List<FinanceTrendPoint> list) {
    for (final point in list.reversed) {
      final match = RegExp(r'^(\d{4})-(\d{2})-(\d{2})').firstMatch(point.time);
      if (match == null) continue;
      final year = int.tryParse(match.group(1) ?? '');
      final month = int.tryParse(match.group(2) ?? '');
      final day = int.tryParse(match.group(3) ?? '');
      if (year != null && month != null && day != null) {
        return DateTime(year, month, day);
      }
    }
    return null;
  }

  Future<FinanceResult<FinanceHistoryPoint>> turnoverHistory(
    int days, {
    bool force = false,
  }) =>
      _load(
        key: _turnoverKey,
        fetch: () => _source.marketTurnover(days),
        parse: (json) => FinanceHistoryPoint.fromJson(json),
        encode: (value) => value.toJson(),
        asOfOf: (list) => dateOfPoint(list.last.date),
        force: force,
      );

  Future<FinanceResult<FinanceHistoryPoint>> etfFlowHistory(
    String secid, {
    bool force = false,
  }) =>
      _load(
        key: '$_etfFlowPrefix$secid',
        fetch: () => _source.etfFlowHistory(secid),
        parse: (json) => FinanceHistoryPoint.fromJson(json),
        encode: (value) => value.toJson(),
        asOfOf: (list) => dateOfPoint(list.last.date),
        force: force,
      );

  static DateTime? _quoteTime(List<FinanceQuote> list) {
    var latest = 0;
    for (final quote in list) {
      if (quote.updatedMs > latest) latest = quote.updatedMs;
    }
    if (latest <= 0) return null;
    final date = DateTime.fromMillisecondsSinceEpoch(latest);
    return date.year < 2000 ? null : date;
  }

  Future<FinanceResult<T>> _load<T>({
    required String key,
    required Future<List<T>> Function() fetch,
    required T Function(Map<String, dynamic>) parse,
    required Map<String, dynamic> Function(T) encode,
    DateTime? Function(List<T>)? asOfOf,
    bool force = false,
    bool refreshOnNewDay = false,
    Set<FinanceSession>? sessions,
  }) async {
    final now = _now();
    if (!force) {
      final cached = await _read(key, parse);
      if (cached != null && cached.data.isNotEmpty) {
        final inWindow = sessions == null || sessions.isEmpty
            ? FinanceTradingClock.inUpdateWindow(now)
            : FinanceTradingClock.anyInWindow(sessions, now);
        final fresh = cached.updatedAt != null &&
            now.difference(cached.updatedAt!).compareTo(maxCacheAge) < 0 &&
            _sameDay(now, cached.updatedAt!);
        // 缓存没带数据时点时用写入时间兜底，避免数据日期一直是 "--"。
        final stamp = cached.asOf ?? cached.updatedAt;
        // 缓存数据停在上一交易日，而当前已进入新的更新窗口：自动取最新，
        // 不必等 30 分钟缓存过期，也不必手动点刷新。
        final previousTradingDay = refreshOnNewDay &&
            inWindow &&
            stamp != null &&
            _dateString(stamp).compareTo(_dateString(now)) < 0;
        if (!inWindow || (fresh && !previousTradingDay)) {
          return FinanceResult<T>(
            data: cached.data,
            stale: !inWindow,
            updatedAt: cached.updatedAt,
            asOf: stamp,
            error: inWindow ? null : '非交易时段展示缓存 · 点刷新可强制更新',
          );
        }
      }
    }
    try {
      final data = await fetch();
      if (data.isEmpty) throw StateError('行情接口未返回数据');
      final fetchedAt = _now();
      // 接口没给数据时点时也用取数时间兜底，并写入缓存供下次读取。
      final asOf = asOfOf?.call(data) ?? fetchedAt;
      await _save(key, data.map(encode).toList(growable: false), asOf);
      return FinanceResult<T>(data: data, updatedAt: fetchedAt, asOf: asOf);
    } catch (e) {
      final cached = await _read(key, parse);
      return FinanceResult<T>(
        data: cached?.data ?? <T>[],
        stale: true,
        updatedAt: cached?.updatedAt,
        asOf: cached?.asOf ?? cached?.updatedAt,
        error: '$e',
      );
    }
  }

  static bool _sameDay(DateTime a, DateTime b) =>
      a.year == b.year && a.month == b.month && a.day == b.day;

  Future<_Cached<T>?> _read<T>(
    String key,
    T Function(Map<String, dynamic>) parse,
  ) async {
    try {
      final json = await LocalStore.readMap(key);
      final items = json?['items'];
      final ts = json?['ts'];
      final asOf = json?['asOf'];
      if (items is! List) return null;
      final data = <T>[];
      for (final item in items) {
        if (item is Map<String, dynamic>) data.add(parse(item));
      }
      return _Cached(
        data: data,
        updatedAt:
            ts is num ? DateTime.fromMillisecondsSinceEpoch(ts.toInt()) : null,
        asOf: asOf is num
            ? DateTime.fromMillisecondsSinceEpoch(asOf.toInt())
            : null,
      );
    } catch (_) {
      return null;
    }
  }

  Future<void> _save(
    String key,
    List<Map<String, dynamic>> items,
    DateTime? asOf,
  ) async {
    try {
      await LocalStore.writeMap(key, <String, dynamic>{
        'ts': _now().millisecondsSinceEpoch,
        'asOf': asOf?.millisecondsSinceEpoch,
        'items': items,
      });
    } catch (_) {
      // 缓存写失败不影响本次展示。
    }
  }
}

class _Cached<T> {
  const _Cached({required this.data, required this.updatedAt, this.asOf});

  final List<T> data;
  final DateTime? updatedAt;
  final DateTime? asOf;
}
