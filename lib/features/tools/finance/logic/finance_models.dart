import 'dart:math' as math;

import 'package:flutter/material.dart';

/// 行情所属市场，决定自动刷新的时间窗。
enum FinanceSession {
  aShare,

  /// A 股：工作日 09:15-11:35 / 12:55-15:35
  hk,

  /// 港股：工作日 09:15-12:10 / 12:55-16:15
  us,

  /// 美股：北京时间夜间，含夏令时边界，给整个晚间窗口
  metal;

  /// 伦敦金现货：近乎 24 小时，全天允许刷新

  bool get isAlways => this == FinanceSession.metal;
}

/// 一个可展示的行情标的。[secid] 为东方财富公开行情接口的标识。
class FinanceInstrument {
  const FinanceInstrument({
    required this.id,
    required this.name,
    required this.secid,
    required this.group,
    this.session = FinanceSession.aShare,
    this.defaultVisible = true,
  });

  final String id;
  final String name;
  final String secid;
  final String group;
  final FinanceSession session;
  final bool defaultVisible;
}

/// 全部内置指数 / 资产。用户可在「大盘指数」页勾选展示项。
const List<FinanceInstrument> kFinanceInstruments = <FinanceInstrument>[
  FinanceInstrument(id: 'sh', name: '上证指数', secid: '1.000001', group: 'A股指数'),
  FinanceInstrument(id: 'sz', name: '深证成指', secid: '0.399001', group: 'A股指数'),
  FinanceInstrument(id: 'kc', name: '科创50', secid: '1.000688', group: 'A股指数'),
  FinanceInstrument(id: 'cy', name: '创业板指', secid: '0.399006', group: 'A股指数'),
  FinanceInstrument(id: 'bj', name: '北证50', secid: '0.899050', group: 'A股指数'),
  FinanceInstrument(
      id: 'hs300', name: '沪深300', secid: '1.000300', group: '风格指数'),
  FinanceInstrument(id: 'sz50', name: '上证50', secid: '1.000016', group: '风格指数'),
  FinanceInstrument(
      id: 'zz500', name: '中证500', secid: '1.000905', group: '风格指数'),
  FinanceInstrument(
      id: 'zz1000', name: '中证1000', secid: '1.000852', group: '风格指数'),
  FinanceInstrument(
      id: 'dividend', name: '中证红利', secid: '1.000922', group: '风格指数'),
  // 南方标普中国 A 股大盘红利低波 50 ETF，作为该指数的可交易代理。
  FinanceInstrument(
      id: 'dividend_low_vol',
      name: '南方红利低波50',
      secid: '1.515450',
      group: '风格指数'),
  FinanceInstrument(id: 'bond', name: '上证国债', secid: '1.000012', group: '风格指数'),
  FinanceInstrument(
      id: 'ndx',
      name: '纳斯达克100',
      secid: '100.NDX',
      group: '全球与商品',
      session: FinanceSession.us),
  FinanceInstrument(
      id: 'spx',
      name: '标普500',
      secid: '100.SPX',
      group: '全球与商品',
      session: FinanceSession.us),
  FinanceInstrument(
      id: 'ks11',
      name: '韩国综指',
      secid: '100.KS11',
      group: '全球与商品',
      session: FinanceSession.hk),
  FinanceInstrument(
      id: 'n225',
      name: '日经225',
      secid: '100.N225',
      group: '全球与商品',
      session: FinanceSession.hk),
  FinanceInstrument(
      id: 'hstech',
      name: '恒生科技',
      secid: '124.HSTECH',
      group: '全球与商品',
      session: FinanceSession.hk),
  FinanceInstrument(
      id: 'gold',
      name: '伦敦金',
      secid: '122.XAU',
      group: '全球与商品',
      session: FinanceSession.metal),
  // 上期所沪铜主力连续；含夜盘，按全天窗口允许刷新。
  FinanceInstrument(
      id: 'cu',
      name: '沪铜主连',
      secid: '113.cum',
      group: '全球与商品',
      session: FinanceSession.metal),
];

FinanceInstrument? instrumentById(String id) {
  for (final item in kFinanceInstruments) {
    if (item.id == id) return item;
  }
  return null;
}

FinanceSession sessionOfSecid(String secid) {
  for (final item in kFinanceInstruments) {
    if (item.secid == secid) return item.session;
  }
  final market = secid.split('.').first;
  if (market == '100') return FinanceSession.us;
  // 124 为东财港股指数（如恒生科技 124.HSTECH）。
  if (market == '124') return FinanceSession.hk;
  if (market == '122' || market == '101') return FinanceSession.metal;
  return FinanceSession.aShare;
}

FinanceInstrument? instrumentBySecid(String secid) {
  for (final item in kFinanceInstruments) {
    if (item.secid == secid) return item;
  }
  return null;
}

/// 一条行情快照。涨跌幅单位为 %，成交额单位为元。
/// [updatedMs] 是接口返回的行情时间（毫秒），不是 App 的取数时间。
@immutable
class FinanceQuote {
  const FinanceQuote({
    required this.code,
    required this.name,
    required this.market,
    required this.price,
    required this.change,
    required this.changePercent,
    required this.turnover,
    this.updatedMs = 0,
    this.prevClose = 0,
    this.openPrice = 0,
  });

  final String code;
  final String name;
  final int market;
  final double price;
  final double change;
  final double changePercent;
  final double turnover;
  final int updatedMs;

  /// 昨收价；接口未返回时由 现价 - 涨跌额 兜底。
  final double prevClose;

  /// 今开价；昨收缺失时作为分时零轴替代。
  final double openPrice;

  bool get up => changePercent > 0;
  bool get down => changePercent < 0;

  /// 分时零轴：昨收优先，其次今开，再退化为现价减涨跌额 / 现价。
  /// 传统分时图以昨收为 0 轴，红色表示高于昨收、绿色表示低于昨收。
  double get baselinePrice {
    if (prevClose > 0) return prevClose;
    // 涨跌额为 0 时无法区分「真平盘」和「接口未给变化值」，
    // 此时 price - change 会退化成现价，不足以当昨收，改用今开。
    if (change != 0) {
      final derived = price - change;
      if (derived > 0) return derived;
    }
    if (openPrice > 0) return openPrice;
    return price;
  }

  Map<String, dynamic> toJson() => <String, dynamic>{
        'code': code,
        'name': name,
        'market': market,
        'price': price,
        'change': change,
        'changePercent': changePercent,
        'turnover': turnover,
        'updatedMs': updatedMs,
        'prevClose': prevClose,
        'openPrice': openPrice,
      };

  factory FinanceQuote.fromJson(Map<String, dynamic> json) => FinanceQuote(
        code: json['code']?.toString() ?? '',
        name: json['name']?.toString() ?? '',
        market: (json['market'] as num?)?.toInt() ?? 1,
        price: _asDouble(json['price']),
        change: _asDouble(json['change']),
        changePercent: _asDouble(json['changePercent']),
        turnover: _asDouble(json['turnover']),
        updatedMs: (json['updatedMs'] as num?)?.toInt() ?? 0,
        prevClose: _asDouble(json['prevClose']),
        openPrice: _asDouble(json['openPrice']),
      );
}

/// 行业板块一行：[upCount] / [downCount] 用于汇总全市场涨跌广度。
@immutable
class FinanceIndustry {
  const FinanceIndustry({
    required this.name,
    required this.changePercent,
    required this.upCount,
    required this.downCount,
    required this.mainFlow,
    required this.turnover,
  });

  final String name;
  final double changePercent;
  final int upCount;
  final int downCount;
  final double mainFlow;
  final double turnover;

  Map<String, dynamic> toJson() => <String, dynamic>{
        'name': name,
        'changePercent': changePercent,
        'upCount': upCount,
        'downCount': downCount,
        'mainFlow': mainFlow,
        'turnover': turnover,
      };

  factory FinanceIndustry.fromJson(Map<String, dynamic> json) =>
      FinanceIndustry(
        name: json['name']?.toString() ?? '',
        changePercent: _asDouble(json['changePercent']),
        upCount: (json['upCount'] as num?)?.toInt() ?? 0,
        downCount: (json['downCount'] as num?)?.toInt() ?? 0,
        mainFlow: _asDouble(json['mainFlow']),
        turnover: _asDouble(json['turnover']),
      );
}

/// 宽基 ETF 的资金流；[mainNet] 为当日主力净流入（元），非申赎份额。
@immutable
class FinanceEtfFlow {
  const FinanceEtfFlow({
    required this.code,
    required this.name,
    required this.price,
    required this.changePercent,
    required this.mainNet,
  });

  final String code;
  final String name;
  final double price;
  final double changePercent;
  final double mainNet;

  Map<String, dynamic> toJson() => <String, dynamic>{
        'code': code,
        'name': name,
        'price': price,
        'changePercent': changePercent,
        'mainNet': mainNet,
      };

  factory FinanceEtfFlow.fromJson(Map<String, dynamic> json) => FinanceEtfFlow(
        code: json['code']?.toString() ?? '',
        name: json['name']?.toString() ?? '',
        price: _asDouble(json['price']),
        changePercent: _asDouble(json['changePercent']),
        mainNet: _asDouble(json['mainNet']),
      );
}

/// 全市场涨跌家数：沪 / 深 / 北三个指数接口字段直接汇总。
@immutable
class FinanceBreadth {
  const FinanceBreadth({
    required this.up,
    required this.down,
    required this.flat,
  });

  final int up;
  final int down;
  final int flat;

  int get total => up + down + flat;

  Map<String, dynamic> toJson() => <String, dynamic>{
        'up': up,
        'down': down,
        'flat': flat,
      };

  factory FinanceBreadth.fromJson(Map<String, dynamic> json) => FinanceBreadth(
        up: (json['up'] as num?)?.toInt() ?? 0,
        down: (json['down'] as num?)?.toInt() ?? 0,
        flat: (json['flat'] as num?)?.toInt() ?? 0,
      );
}

/// 每日收盘后的涨跌家数快照，历史由本地逐日累积。
@immutable
class FinanceBreadthPoint {
  const FinanceBreadthPoint({
    required this.date,
    required this.up,
    required this.down,
    required this.flat,
  });

  final String date;
  final int up;
  final int down;
  final int flat;

  Map<String, dynamic> toJson() => <String, dynamic>{
        'date': date,
        'up': up,
        'down': down,
        'flat': flat,
      };

  factory FinanceBreadthPoint.fromJson(Map<String, dynamic> json) =>
      FinanceBreadthPoint(
        date: json['date']?.toString() ?? '',
        up: (json['up'] as num?)?.toInt() ?? 0,
        down: (json['down'] as num?)?.toInt() ?? 0,
        flat: (json['flat'] as num?)?.toInt() ?? 0,
      );
}

/// 一根日线：[close] 用于分位，[amount] 为当日成交额（元）。
@immutable
class FinanceHistoryPoint {
  const FinanceHistoryPoint({
    required this.date,
    required this.close,
    this.open = 0,
    this.high = 0,
    this.low = 0,
    this.volume = 0,
    this.amount = 0,
  });

  final String date;
  final double open;
  final double close;
  final double high;
  final double low;
  final double volume;
  final double amount;

  Map<String, dynamic> toJson() => <String, dynamic>{
        'date': date,
        'open': open,
        'close': close,
        'high': high,
        'low': low,
        'volume': volume,
        'amount': amount,
      };

  factory FinanceHistoryPoint.fromJson(Map<String, dynamic> json) =>
      FinanceHistoryPoint(
        date: json['date']?.toString() ?? '',
        open: _asDouble(json['open']),
        close: _asDouble(json['close']),
        high: _asDouble(json['high']),
        low: _asDouble(json['low']),
        volume: _asDouble(json['volume']),
        amount: _asDouble(json['amount']),
      );
}

/// 回测可配置的资产腿。[weight] 为百分比，[cash] 代表不计价格的现金腿。
@immutable
class BacktestLeg {
  const BacktestLeg({
    required this.id,
    required this.secid,
    required this.weight,
    this.cash = false,
    this.cashAnnualRate = 2.0,
  });

  final String id;
  final String secid;
  final double weight;
  final bool cash;
  final double cashAnnualRate;

  Map<String, dynamic> toJson() => <String, dynamic>{
        'id': id,
        'secid': secid,
        'weight': weight,
        'cash': cash,
        'cashAnnualRate': cashAnnualRate,
      };

  factory BacktestLeg.fromJson(Map<String, dynamic> json) => BacktestLeg(
        id: json['id']?.toString() ?? '',
        secid: json['secid']?.toString() ?? '',
        weight: (json['weight'] as num?)?.toDouble() ?? 0,
        cash: json['cash'] == true,
        cashAnnualRate: (json['cashAnnualRate'] as num?)?.toDouble() ?? 2,
      );
}

/// 净值曲线上的一点：[value] 为归一净值，[drawdown] 为相对历史峰值的回撤比例（<=0）。
@immutable
class BacktestPoint {
  const BacktestPoint({
    required this.date,
    required this.value,
    required this.drawdown,
  });

  final String date;
  final double value;
  final double drawdown;
}

/// 回测汇总：年化、最大回撤、波动、夏普与曲线。
@immutable
class BacktestResult {
  const BacktestResult({
    required this.points,
    required this.benchmark,
    required this.annualReturn,
    required this.maxDrawdown,
    required this.volatility,
    required this.sharpe,
    required this.totalReturn,
    this.drawdownSpan,
  });

  final List<BacktestPoint> points;
  final List<BacktestPoint> benchmark;
  final double annualReturn;
  final double maxDrawdown;
  final double volatility;
  final double sharpe;
  final double totalReturn;

  /// 最大回撤发生的区间（峰值→谷底→修复），无回撤时为 null。
  final DrawdownSpan? drawdownSpan;
}

/// 最大回撤区间：[peak] 为回撤前净值高点，[trough] 为最大回撤谷底，
/// [recovery] 为净值首次回到该高点的下标（尚未修复则为 null）。
@immutable
class DrawdownSpan {
  const DrawdownSpan({
    required this.peak,
    required this.trough,
    this.recovery,
  });

  final int peak;
  final int trough;
  final int? recovery;
}

/// 从净值序列中定位最大回撤区间，供图表着色与文字标注复用。
DrawdownSpan? findMaxDrawdownSpan(List<BacktestPoint> points) {
  if (points.isEmpty) return null;
  var trough = 0;
  for (var i = 1; i < points.length; i++) {
    if (points[i].drawdown < points[trough].drawdown) trough = i;
  }
  if (points[trough].drawdown >= -1e-9) return null;
  var peak = trough;
  for (var i = trough; i >= 0; i--) {
    if (points[i].drawdown >= -1e-9) {
      peak = i;
      break;
    }
  }
  final target = points[peak].value;
  int? recovery;
  for (var i = trough + 1; i < points.length; i++) {
    if (points[i].value >= target - 1e-9) {
      recovery = i;
      break;
    }
  }
  return DrawdownSpan(peak: peak, trough: trough, recovery: recovery);
}

/// 分时的一分钟点。
@immutable
class FinanceTrendPoint {
  const FinanceTrendPoint({
    required this.time,
    required this.price,
    required this.average,
    this.volume = 0,
  });

  final String time;
  final double price;
  final double average;
  final double volume;

  Map<String, dynamic> toJson() => <String, dynamic>{
        'time': time,
        'price': price,
        'average': average,
        'volume': volume,
      };

  factory FinanceTrendPoint.fromJson(Map<String, dynamic> json) =>
      FinanceTrendPoint(
        time: json['time']?.toString() ?? '',
        price: _asDouble(json['price']),
        average: _asDouble(json['average']),
        volume: _asDouble(json['volume']),
      );
}

/// 统一的网络 / 缓存结果。
/// [stale] 表示展示的是上次缓存，不是最新行情；[asOf] 是数据自身对应的时间点。
class FinanceResult<T> {
  const FinanceResult({
    required this.data,
    this.stale = false,
    this.updatedAt,
    this.asOf,
    this.error,
  });

  final List<T> data;
  final bool stale;
  final DateTime? updatedAt;
  final DateTime? asOf;
  final String? error;

  bool get hasData => data.isNotEmpty;
}

/// 按日期对齐两条日线，返回「分子 / 分母」比值序列。
/// 只保留两边都有的交易日，分母为 0 的点跳过。
List<FinanceHistoryPoint> buildRatioSeries(
  List<FinanceHistoryPoint> numerator,
  List<FinanceHistoryPoint> denominator,
) {
  final right = <String, double>{
    for (final point in denominator)
      if (point.close != 0) point.date: point.close,
  };
  final result = <FinanceHistoryPoint>[];
  for (final point in numerator) {
    final base = right[point.date];
    if (base == null || base == 0) continue;
    result.add(
      FinanceHistoryPoint(date: point.date, close: point.close / base),
    );
  }
  return result;
}

/// 简单移动均线：第 i 项为 [values] 中前 [period] 项的均值，不足 [period] 项为 null。
List<double?> movingAverage(List<double> values, int period) {
  if (period <= 0) return List<double?>.filled(values.length, null);
  final result = List<double?>.filled(values.length, null);
  var sum = 0.0;
  for (var i = 0; i < values.length; i++) {
    sum += values[i];
    if (i >= period) sum -= values[i - period];
    if (i >= period - 1) result[i] = sum / period;
  }
  return result;
}

/// MACD 一点：[histogram] 为国内常见的 (DIF - DEA) * 2。
class MacdPoint {
  const MacdPoint({
    required this.dif,
    required this.dea,
    required this.histogram,
  });

  final double dif;
  final double dea;
  final double histogram;
}

List<double> _ema(List<double> values, int period) {
  if (values.isEmpty) return const <double>[];
  final safe = period < 1 ? 1 : period;
  final alpha = 2 / (safe + 1);
  final result = <double>[values.first];
  for (var i = 1; i < values.length; i++) {
    result.add(values[i] * alpha + result.last * (1 - alpha));
  }
  return result;
}

/// MACD：快/慢 EMA 之差为 DIF，DIF 的 EMA 为 DEA，柱为差值两倍。
/// 分时（分钟线）同样可复用，界面上称为 MACDFS。
List<MacdPoint> macd(
  List<double> values, {
  int fast = 12,
  int slow = 26,
  int signal = 9,
}) {
  if (values.isEmpty) return const <MacdPoint>[];
  final f = fast < 1 ? 12 : fast;
  final s = slow <= f ? f + 1 : slow;
  final sig = signal < 1 ? 9 : signal;
  final fastEma = _ema(values, f);
  final slowEma = _ema(values, s);
  final dif = <double>[
    for (var i = 0; i < values.length; i++) fastEma[i] - slowEma[i],
  ];
  final dea = _ema(dif, sig);
  return <MacdPoint>[
    for (var i = 0; i < values.length; i++)
      MacdPoint(
        dif: dif[i],
        dea: dea[i],
        histogram: (dif[i] - dea[i]) * 2,
      ),
  ];
}

/// KDJ 一点：K/D 平滑，J = 3K - 2D。
class KdjPoint {
  const KdjPoint({required this.k, required this.d, required this.j});

  final double k;
  final double d;
  final double j;
}

List<KdjPoint> kdj(
  List<FinanceHistoryPoint> points, {
  int n = 9,
  int m1 = 3,
  int m2 = 3,
}) {
  if (points.isEmpty) return const <KdjPoint>[];
  final period = n < 2 ? 9 : n;
  final smoothK = m1 < 1 ? 3 : m1;
  final smoothD = m2 < 1 ? 3 : m2;
  var k = 50.0;
  var d = 50.0;
  final result = <KdjPoint>[];
  for (var i = 0; i < points.length; i++) {
    final start = i - period + 1 < 0 ? 0 : i - period + 1;
    final window = points.sublist(start, i + 1);
    final high = window.map((p) => p.high).reduce((a, b) => a > b ? a : b);
    final low = window.map((p) => p.low).reduce((a, b) => a < b ? a : b);
    final close = points[i].close;
    final rsv = (high - low).abs() < 1e-9
        ? k
        : ((close - low) / (high - low) * 100).clamp(0.0, 100.0);
    k = ((smoothK - 1) * k + rsv) / smoothK;
    d = ((smoothD - 1) * d + k) / smoothD;
    result.add(KdjPoint(k: k, d: d, j: 3 * k - 2 * d));
  }
  return result;
}

/// 当前值在历史序列中的百分位（0~100）。
double percentileOf(List<double> values, double current) {
  if (values.isEmpty) return 0;
  var count = 0;
  for (final value in values) {
    if (value <= current) count++;
  }
  return count / values.length * 100;
}

DateTime? dateOfPoint(String date) {
  final parts = date.split('-');
  if (parts.length < 3) return null;
  final year = int.tryParse(parts[0]);
  final month = int.tryParse(parts[1]);
  final day = int.tryParse(parts[2].substring(0, parts[2].length.clamp(0, 2)));
  if (year == null || month == null || day == null) return null;
  return DateTime(year, month, day);
}

/// 按日期对齐的收盘价矩阵：date -> secid -> close。
/// 只保留所有腿都有报价的交易日，保证再平衡口径一致。
Map<String, Map<String, double>> alignCloses(
  Map<String, List<FinanceHistoryPoint>> series,
) {
  if (series.isEmpty) return <String, Map<String, double>>{};
  final sets = series.values
      .map((list) => list.map((p) => p.date).toSet())
      .toList(growable: false);
  final common = sets.first;
  for (final set in sets.skip(1)) {
    common.retainAll(set);
  }
  final result = <String, Map<String, double>>{};
  for (final date in common) {
    final row = <String, double>{};
    for (final entry in series.entries) {
      for (final point in entry.value) {
        if (point.date == date) {
          row[entry.key] = point.close;
          break;
        }
      }
    }
    if (row.values.every((value) => value > 0)) result[date] = row;
  }
  return result;
}

/// 组合回测：固定权重 + 每交易日再平衡；现金腿按 [cashAnnualRate] 年化单利累积。
/// [benchmarkCloses] 传入基准指数的 date->close，用于同图对比。
BacktestResult runBacktest({
  required Map<String, Map<String, double>> aligned,
  required List<BacktestLeg> legs,
  required Map<String, double> benchmarkCloses,
}) {
  const tradingDays = 252.0;
  final active = legs.where((leg) => leg.weight > 0).toList(growable: false);
  final totalWeight = active.fold<double>(0, (sum, leg) => sum + leg.weight);
  final dates = aligned.keys.toList()..sort();
  final points = <BacktestPoint>[];
  final benchmark = <BacktestPoint>[];
  if (dates.isEmpty || totalWeight <= 0) {
    return const BacktestResult(
      points: <BacktestPoint>[],
      benchmark: <BacktestPoint>[],
      annualReturn: 0,
      maxDrawdown: 0,
      volatility: 0,
      sharpe: 0,
      totalReturn: 0,
    );
  }

  final dailyReturns = <double>[];
  var value = 1.0;
  var peak = 1.0;
  var maxDrawdown = 0.0;
  final firstDate = dates.first;
  final benchBase = benchmarkCloses[firstDate] ?? 0;
  var benchValue = 1.0;
  var benchPeak = 1.0;

  for (var i = 0; i < dates.length; i++) {
    final date = dates[i];
    final row = aligned[date]!;
    if (i > 0) {
      final prevDate = dates[i - 1];
      final prevRow = aligned[prevDate]!;
      var weightedReturn = 0.0;
      for (final leg in active) {
        final share = leg.weight / totalWeight;
        if (leg.cash) {
          weightedReturn += share * leg.cashAnnualRate / 100 / tradingDays;
        } else {
          final prev = prevRow[leg.secid];
          final now = row[leg.secid];
          if (prev != null && now != null && prev > 0) {
            weightedReturn += share * (now / prev - 1);
          }
        }
      }
      value *= (1 + weightedReturn);
      dailyReturns.add(weightedReturn);

      final benchNow = benchmarkCloses[date];
      if (benchBase > 0 && benchNow != null) {
        benchValue = benchNow / benchBase;
        if (benchValue > benchPeak) benchPeak = benchValue;
      }
    }
    if (value > peak) peak = value;
    final drawdown = peak > 0 ? value / peak - 1 : 0.0;
    if (drawdown < maxDrawdown) maxDrawdown = drawdown;
    points.add(BacktestPoint(date: date, value: value, drawdown: drawdown));
    benchmark.add(BacktestPoint(
      date: date,
      value: benchValue,
      drawdown: benchPeak > 0 ? benchValue / benchPeak - 1 : 0.0,
    ));
  }

  final years = dates.length / tradingDays;
  final totalReturn = value - 1;
  final annualReturn =
      years > 0 && value > 0 ? math.pow(value, 1 / years).toDouble() - 1 : 0.0;
  final mean = dailyReturns.isEmpty
      ? 0.0
      : dailyReturns.reduce((a, b) => a + b) / dailyReturns.length;
  final variance = dailyReturns.isEmpty
      ? 0.0
      : dailyReturns
              .map((r) => (r - mean) * (r - mean))
              .reduce((a, b) => a + b) /
          dailyReturns.length;
  final volatility =
      variance > 0 ? _sqrt(variance) * _sqrt(tradingDays) * 100 : 0.0;
  final sharpe = volatility > 0 ? (mean * tradingDays * 100) / volatility : 0.0;

  return BacktestResult(
    points: points,
    benchmark: benchmark,
    annualReturn: annualReturn * 100,
    maxDrawdown: maxDrawdown * 100,
    volatility: volatility,
    sharpe: sharpe,
    totalReturn: totalReturn * 100,
    drawdownSpan: findMaxDrawdownSpan(points),
  );
}

double _sqrt(double value) => value <= 0 ? 0 : math.sqrt(value);

double _asDouble(dynamic value) {
  if (value is num) return value.toDouble();
  if (value == null || value == '-') return 0;
  return double.tryParse(value.toString()) ?? 0;
}
