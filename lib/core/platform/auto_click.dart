import 'package:flutter/services.dart';

/// 自动点击的原生桥（Android）。
///
/// 真正的手势由无障碍服务 `dispatchGesture` 发出，悬浮控制面板由前台 Service
/// 管理；Dart 只负责权限引导、把配置下发给原生、以及启停。
class AutoClickBridge {
  AutoClickBridge._();

  static const MethodChannel _channel = MethodChannel('toolbox/auto_click');

  /// 悬浮面板「取点」回调：坐标是屏幕宽高的百分比（0~100）。
  static void Function(double x, double y)? _pointListener;

  /// 悬浮面板列表改动回调：参数是改动后的完整动作 id 顺序。
  /// 原生只回传 id，具体动作由 Dart 按 id 查回，避免双份数据漂移。
  static void Function(List<String> ids)? _actionsChangedListener;

  static Future<bool> _bool(String method, [Map<String, Object?>? args]) async {
    try {
      return await _channel.invokeMethod<bool>(method, args) ?? false;
    } on MissingPluginException {
      return false;
    } on PlatformException {
      return false;
    }
  }

  static Future<bool> canDrawOverlay() => _bool('canDraw');

  static Future<bool> requestOverlayPermission() => _bool('requestPermission');

  static Future<bool> isAccessibilityEnabled() => _bool('accessibilityEnabled');

  static Future<bool> openAccessibilitySettings() =>
      _bool('openAccessibilitySettings');

  /// [config] 结构见 AutoClickConfig.toJson()。权限不全或系统版本过低返回 false。
  static Future<bool> start(Map<String, dynamic> config) => _bool(
        'start',
        Map<String, Object?>.from(config),
      );

  /// 面板已经挂在屏幕上时热更新动作序列（不改变正在运行的状态）。
  static Future<bool> updateConfig(Map<String, dynamic> config) => _bool(
        'update',
        Map<String, Object?>.from(config),
      );

  static Future<void> stop() async {
    try {
      await _channel.invokeMethod<void>('stop');
    } on MissingPluginException {
      return;
    } on PlatformException {
      return;
    }
  }

  static Future<bool> isRunning() => _bool('isRunning');

  static bool _handlerInstalled = false;

  static void Function(double x, double y)? get currentPointListener =>
      _pointListener;
  static void Function(List<String> ids)? get currentActionsListener =>
      _actionsChangedListener;

  /// 注册 / 取消「取点」与列表改动回调；传 null 表示停止监听某一类。
  static void listen(
    void Function(double x, double y)? pointListener,
    void Function(List<String> ids)? actionsChangedListener,
  ) {
    _pointListener = pointListener;
    _actionsChangedListener = actionsChangedListener;
    if (_handlerInstalled) return;
    _handlerInstalled = true;
    _channel.setMethodCallHandler((call) async {
      final args = call.arguments;
      if (call.method == 'onPointPicked' && args is Map) {
        final x = args['x'];
        final y = args['y'];
        if (x is num && y is num) {
          _pointListener?.call(x.toDouble(), y.toDouble());
        }
      } else if (call.method == 'onActionsChanged' && args is Map) {
        final raw = args['ids'];
        if (raw is List) {
          _actionsChangedListener?.call(
            raw.map((e) => e.toString()).toList(growable: false),
          );
        }
      }
      return null;
    });
  }

  /// 兼容旧调用点：只注册取点回调。
  static void listenPoints(void Function(double x, double y)? listener) =>
      listen(listener, null);
}

/// 可注入包装：widget 测试不碰原生通道。
class AutoClickHost {
  const AutoClickHost({
    this.canDraw = _canDraw,
    this.requestOverlay = _requestOverlay,
    this.accessibility = _accessibility,
    this.openSettings = _openSettings,
    this.start = _start,
    this.stop = _stop,
    this.isRunning = _isRunning,
    this.updateConfig = _updateConfig,
    this.listenPoints = _listenPoints,
    this.listenActions = _listenActions,
  });

  final Future<bool> Function() canDraw;
  final Future<bool> Function() requestOverlay;
  final Future<bool> Function() accessibility;
  final Future<bool> Function() openSettings;
  final Future<bool> Function(Map<String, dynamic> config) start;
  final Future<void> Function() stop;
  final Future<bool> Function() isRunning;

  /// 面板在屏时同步配置；测试可传 null 关掉热更新。
  final Future<bool> Function(Map<String, dynamic> config)? updateConfig;

  /// 注册取点回调；传 null 表示这次会话不支持取点。
  final void Function(void Function(double x, double y)? listener)?
      listenPoints;

  /// 注册列表改动回调；传 null 表示不监听悬浮面板内的删除 / 排序。
  final void Function(void Function(List<String> ids)? listener)? listenActions;

  static Future<bool> _canDraw() => AutoClickBridge.canDrawOverlay();
  static Future<bool> _requestOverlay() =>
      AutoClickBridge.requestOverlayPermission();
  static Future<bool> _accessibility() =>
      AutoClickBridge.isAccessibilityEnabled();
  static Future<bool> _openSettings() =>
      AutoClickBridge.openAccessibilitySettings();
  static Future<bool> _start(Map<String, dynamic> config) =>
      AutoClickBridge.start(config);
  static Future<void> _stop() => AutoClickBridge.stop();
  static Future<bool> _isRunning() => AutoClickBridge.isRunning();
  static Future<bool> _updateConfig(Map<String, dynamic> config) =>
      AutoClickBridge.updateConfig(config);
  static void _listenPoints(void Function(double x, double y)? listener) =>
      AutoClickBridge.listen(listener, AutoClickBridge.currentActionsListener);
  static void _listenActions(void Function(List<String> ids)? listener) =>
      AutoClickBridge.listen(AutoClickBridge.currentPointListener, listener);
}
