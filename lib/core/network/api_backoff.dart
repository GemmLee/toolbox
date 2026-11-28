/// 公共 API 请求退避器：失败后按指数退避冷却，冷却期内拒绝再次请求。
///
/// 只按调用方给的 [key] 区分资源，不持久化；重启应用后重新计数。
class ApiBackoff {
  ApiBackoff({DateTime Function()? now, this.base = const Duration(seconds: 5)})
      : _now = now ?? DateTime.now;

  final DateTime Function() _now;
  final Duration base;

  /// 429 与 5xx 的退避上限。
  static const Duration maxDelay = Duration(minutes: 10);

  final Map<String, _State> _states = <String, _State>{};

  /// 当前是否处于冷却期。
  bool isCooling(String key) {
    final state = _states[key];
    if (state == null) return false;
    return _now().isBefore(state.until);
  }

  /// 冷却剩余秒数（未冷却返回 0）。
  int remainingSeconds(String key) {
    final state = _states[key];
    if (state == null) return 0;
    final seconds = state.until.difference(_now()).inSeconds;
    return seconds > 0 ? seconds : 0;
  }

  /// 冷却期提示语，可拼进异常消息；未冷却返回 null。
  String? message(String key) {
    final state = _states[key];
    if (state == null) return null;
    final seconds = state.until.difference(_now()).inSeconds;
    if (seconds <= 0) {
      _states.remove(key);
      return null;
    }
    return seconds >= 60
        ? '请求过于频繁，请 ${(seconds / 60).ceil()} 分钟后重试'
        : '请求过于频繁，请 $seconds 秒后重试';
  }

  /// 记录一次失败。429 优先用服务端 [retryAfter] 秒数，否则指数退避。
  void noteFailure(String key, {int? statusCode, int? retryAfter}) {
    final state = _states.putIfAbsent(key, () => _State());
    state.failures++;
    final Duration delay;
    if (statusCode == 429) {
      final server = retryAfter ?? 30;
      final capped = server.clamp(1, maxDelay.inSeconds);
      delay = Duration(seconds: capped) > _exponential(state.failures)
          ? Duration(seconds: capped)
          : _exponential(state.failures);
    } else {
      delay = _exponential(state.failures);
    }
    state.until = _now().add(delay);
  }

  /// 成功或主动重置：清空该 key 的失败计数。
  void noteSuccess(String key) => _states.remove(key);

  void reset() => _states.clear();

  Duration _exponential(int failures) {
    var seconds = base.inSeconds * (1 << (failures - 1).clamp(0, 10));
    if (seconds > maxDelay.inSeconds) seconds = maxDelay.inSeconds;
    return Duration(seconds: seconds);
  }
}

class _State {
  int failures = 0;
  DateTime until = DateTime.fromMillisecondsSinceEpoch(0);
}

/// 从 `Retry-After` 头解析秒数（支持秒数与 HTTP-date）；非法值返回 null。
int? parseRetryAfter(String? value, {DateTime Function()? now}) {
  if (value == null) return null;
  final text = value.trim();
  final seconds = int.tryParse(text);
  if (seconds != null) return seconds < 0 ? 0 : seconds;
  // HTTP-date: "Wed, 21 Oct 2015 07:28:00 GMT"
  final match = RegExp(
    r'(\d{1,2})\s+([A-Za-z]{3})\s+(\d{4})\s+(\d{2}):(\d{2}):(\d{2})',
  ).firstMatch(text);
  if (match == null) return null;
  const months = <String>[
    'Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun',
    'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec',
  ];
  final month = months.indexOf(match.group(2)!);
  if (month < 0) return null;
  final date = DateTime.utc(
    int.parse(match.group(3)!),
    month + 1,
    int.parse(match.group(1)!),
    int.parse(match.group(4)!),
    int.parse(match.group(5)!),
    int.parse(match.group(6)!),
  );
  final delta = date.difference((now ?? DateTime.now)().toUtc()).inSeconds;
  return delta > 0 ? delta : 0;
}
