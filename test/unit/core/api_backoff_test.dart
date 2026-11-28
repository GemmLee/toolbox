import 'package:flutter_test/flutter_test.dart';
import 'package:toolbox/core/network/api_backoff.dart';

void main() {
  late DateTime now;
  late ApiBackoff backoff;

  setUp(() {
    now = DateTime(2026, 11, 27, 12);
    backoff = ApiBackoff(now: () => now);
  });

  test('首次失败进入 5 秒冷却，冷却期提示秒数', () {
    expect(backoff.isCooling('news'), isFalse);
    backoff.noteFailure('news', statusCode: 500);
    expect(backoff.isCooling('news'), isTrue);
    expect(backoff.message('news'), contains('5 秒后重试'));
    now = now.add(const Duration(seconds: 5));
    expect(backoff.isCooling('news'), isFalse);
    expect(backoff.message('news'), isNull);
  });

  test('连续失败指数退避且封顶 10 分钟', () {
    backoff.noteFailure('news', statusCode: 500);
    backoff.noteFailure('news', statusCode: 500);
    backoff.noteFailure('news', statusCode: 500);
    expect(backoff.message('news'), contains('20 秒后重试'));
    for (var i = 0; i < 20; i++) {
      backoff.noteFailure('news', statusCode: 500);
    }
    expect(backoff.message('news'), contains('10 分钟后重试'));
  });

  test('429 优先采用 Retry-After 秒数', () {
    backoff.noteFailure('news', statusCode: 429, retryAfter: 90);
    expect(backoff.message('news'), contains('2 分钟后重试'));
  });

  test('不同资源互不干扰，成功后清零', () {
    backoff.noteFailure('news', statusCode: 500);
    expect(backoff.isCooling('aihot'), isFalse);
    backoff.noteSuccess('news');
    expect(backoff.isCooling('news'), isFalse);
  });

  test('解析 Retry-After 秒数与 HTTP-date', () {
    expect(parseRetryAfter('42'), 42);
    expect(parseRetryAfter('0'), 0);
    expect(parseRetryAfter('bad'), isNull);
    expect(
      parseRetryAfter(
        'Wed, 21 Oct 2015 07:28:00 GMT',
        now: () => DateTime.utc(2015, 10, 21, 7, 27, 30),
      ),
      30,
    );
  });
}
