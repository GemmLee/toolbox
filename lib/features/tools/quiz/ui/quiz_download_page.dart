import 'package:flutter/material.dart';

import '../../../../core/formatters.dart';
import '../../../../core/platform/browser_opener.dart';
import '../../../../core/settings/tool_texts.dart';
import '../../../../core/widgets/app_widgets.dart';
import '../../../../core/widgets/stagger_in.dart';
import '../logic/quiz_remote_index.dart';
import 'quiz_resource_url_dialog.dart';

/// 刷题助手「下载」页：列出线上题库，点「下载」交给系统浏览器保存 JSON。
///
/// 自己带标题栏（与「刷题」「搜题」两页同高），嵌入外壳时不会被状态栏盖住。
class DownloadStationPage extends StatefulWidget {
  const DownloadStationPage({super.key, this.indexService, this.opener});

  final QuizIndexService? indexService;
  final BrowserOpener? opener;

  @override
  State<DownloadStationPage> createState() => _DownloadStationPageState();
}

class _DownloadStationPageState extends State<DownloadStationPage> {
  late QuizIndexService _indexService;
  List<QuizRemoteFile> _banks = const <QuizRemoteFile>[];
  bool _loading = true;
  String? _error;
  String? _openingId;

  @override
  void initState() {
    super.initState();
    _indexService = widget.indexService ?? QuizIndexService.defaultChain();
    _load();
  }

  @override
  void dispose() {
    if (!identical(_indexService, widget.indexService)) _indexService.dispose();
    super.dispose();
  }

  /// 首次进入显示整页加载；之后刷新留在列表上由下拉指示器反馈，
  /// 刷新失败时已有题库保持不动，只提示原因。
  ///
  /// [userInitiated]：用户主动点刷新 / 重试时清掉失败冷却，点了就该真的再试一次。
  Future<void> _load({bool userInitiated = false}) async {
    if (userInitiated) _indexService.backoff.reset();
    final initial = _banks.isEmpty;
    if (initial) {
      setState(() {
        _loading = true;
        _error = null;
      });
    }
    String? failure;
    List<QuizRemoteFile>? loaded;
    try {
      loaded = await _indexService.fetch();
    } on QuizIndexException catch (e) {
      failure = e.message;
    } catch (_) {
      failure = tr('网络请求失败，请稍后重试');
    }
    if (!mounted) return;
    final list = loaded;
    if (list != null) {
      setState(() {
        _banks = list;
        _loading = false;
      });
      return;
    }
    final reason = failure ?? tr('网络请求失败，请稍后重试');
    if (!initial) {
      showToast(context, reason);
      return;
    }
    setState(() {
      _error = reason;
      _loading = false;
    });
  }

  Future<void> _editBaseUrl() async {
    final value = await showResourceBaseUrlDialog(context);
    final service = await applyResourceBaseUrl(value);
    if (service == null || !mounted) return;
    final previous = _indexService;
    _indexService = service;
    if (!identical(previous, widget.indexService)) previous.dispose();
    _reload();
  }

  /// 用户主动触发的加载：刷新按钮、下拉、重试、改完资源域名。
  Future<void> _reload() => _load(userInitiated: true);

  Future<void> _open(QuizRemoteFile file) async {
    if (_openingId != null) return;
    setState(() => _openingId = file.id);
    final opener = widget.opener ?? BrowserOpener();
    final ok = await opener.open(file.downloadUrl(_indexService.usedBaseUrl));
    if (!mounted) return;
    setState(() => _openingId = null);
    if (!ok) showToast(context, tr('无法打开浏览器，请检查系统设置'));
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: Stack(
        children: <Widget>[
          // 顶部一层主题色渐变 + 两枚柔光圆，从状态栏一直铺到标题卡下方。
          const Positioned.fill(
            child: IgnorePointer(child: _HeaderBackdrop()),
          ),
          Scaffold(
            backgroundColor: Colors.transparent,
            appBar: AppBar(
              title: Text(tr('题库资源')),
              backgroundColor: Colors.transparent,
              scrolledUnderElevation: 0,
              actions: <Widget>[
                IconButton(
                  key: const ValueKey('download-station-edit-url'),
                  icon: const Icon(Icons.link_outlined),
                  tooltip: tr('资源域名'),
                  onPressed: _editBaseUrl,
                ),
                IconButton(
                  key: const ValueKey('download-station-refresh'),
                  icon: const Icon(Icons.refresh),
                  tooltip: tr('刷新'),
                  onPressed: _loading ? null : _reload,
                ),
              ],
            ),
            body: AnimatedSwitcher(
              duration: const Duration(milliseconds: 220),
              switchInCurve: Curves.easeOutCubic,
              switchOutCurve: Curves.easeInCubic,
              transitionBuilder: (child, animation) => FadeTransition(
                opacity: animation,
                child: SlideTransition(
                  position: Tween<Offset>(
                    begin: const Offset(0, 0.02),
                    end: Offset.zero,
                  ).animate(animation),
                  child: child,
                ),
              ),
              child: _body(),
            ),
          ),
        ],
      ),
    );
  }

  Widget _body() {
    final theme = Theme.of(context);
    if (_loading) {
      return const Center(
        key: ValueKey('download-station-loading'),
        child: CircularProgressIndicator(),
      );
    }
    final error = _error;
    if (error != null || _banks.isEmpty) {
      return RefreshIndicator(
        key: const ValueKey('download-station-error'),
        onRefresh: _reload,
        child: ListView(
          physics: const AlwaysScrollableScrollPhysics(),
          children: <Widget>[
            SizedBox(
              height: MediaQuery.sizeOf(context).height * 0.5,
              child: Center(
                child: EmptyState(
                  icon: Icons.cloud_off_outlined,
                  text: error ?? tr('暂无可下载资源'),
                  action: FilledButton(
                    key: const ValueKey('download-station-retry'),
                    onPressed: _reload,
                    child: Text(tr('重试')),
                  ),
                ),
              ),
            ),
          ],
        ),
      );
    }
    var questions = 0;
    var size = 0;
    for (final file in _banks) {
      questions += file.questions;
      size += file.size;
    }
    return RefreshIndicator(
      key: const ValueKey('download-station-list'),
      onRefresh: _reload,
      child: ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.fromLTRB(16, 4, 16, 24),
        children: <Widget>[
          _HeroBanner(count: _banks.length, questions: questions, size: size),
          const SizedBox(height: 12),
          Card(
            clipBehavior: Clip.antiAlias,
            child: Column(
              children: <Widget>[
                for (var i = 0; i < _banks.length; i++)
                  StaggerIn(
                    key: ValueKey('download-station-${_banks[i].id}'),
                    index: i,
                    child: Column(
                      children: <Widget>[
                        if (i > 0)
                          Divider(
                            height: 1,
                            indent: 16,
                            endIndent: 16,
                            color: theme.colorScheme.outlineVariant
                                .withOpacity(0.6),
                          ),
                        _BankRow(
                          file: _banks[i],
                          busy: _openingId == _banks[i].id,
                          onPressed: _openingId == null
                              ? () => _open(_banks[i])
                              : null,
                        ),
                      ],
                    ),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// 标题下方的统计卡：主题色实底，右侧一枚出血的大图标做装饰。
class _HeroBanner extends StatelessWidget {
  const _HeroBanner({
    required this.count,
    required this.questions,
    required this.size,
  });

  final int count;
  final int questions;
  final int size;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final deep = Color.lerp(scheme.primary, Colors.black, 0.22)!;
    final meta = <String>[
      if (questions > 0) trf('共 {q} 题', {'q': questions}),
      if (size > 0) formatStorageSize(size),
    ].join(' · ');
    return Container(
      key: const ValueKey('download-station-hero'),
      height: 92,
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(18),
        gradient: LinearGradient(
          colors: <Color>[scheme.primary, deep],
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ),
      ),
      child: Stack(
        children: <Widget>[
          Positioned(
            right: -26,
            top: -34,
            child: Icon(
              Icons.cloud_download_outlined,
              size: 150,
              color: scheme.onPrimary.withOpacity(0.16),
            ),
          ),
          Positioned(
            left: 18,
            top: 18,
            bottom: 18,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisAlignment: MainAxisAlignment.center,
              children: <Widget>[
                Text(
                  trf('{n} 个在线题库', {'n': count}),
                  style: Theme.of(context).textTheme.titleMedium?.copyWith(
                        color: scheme.onPrimary,
                        fontWeight: FontWeight.w700,
                      ),
                ),
                if (meta.isNotEmpty) ...<Widget>[
                  const SizedBox(height: 4),
                  Text(
                    meta,
                    style: Theme.of(context).textTheme.bodySmall?.copyWith(
                          color: scheme.onPrimary.withOpacity(0.86),
                        ),
                  ),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// 一行题库：图标 + 名称 + 题数/题型/大小 + 下载按钮。
class _BankRow extends StatelessWidget {
  const _BankRow({
    required this.file,
    required this.busy,
    required this.onPressed,
  });

  final QuizRemoteFile file;
  final bool busy;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final meta = <String>[file.metaLabel, file.sizeLabel]
        .where((s) => s.isNotEmpty)
        .join(' · ');
    return ListTile(
      contentPadding: const EdgeInsets.fromLTRB(16, 2, 12, 2),
      leading: Container(
        width: 38,
        height: 38,
        decoration: BoxDecoration(
          color: theme.colorScheme.primaryContainer,
          borderRadius: BorderRadius.circular(12),
        ),
        child: Icon(
          Icons.description_outlined,
          size: 20,
          color: theme.colorScheme.onPrimaryContainer,
        ),
      ),
      title: Text(
        file.title,
        maxLines: 2,
        overflow: TextOverflow.ellipsis,
        style:
            theme.textTheme.bodyMedium?.copyWith(fontWeight: FontWeight.w600),
      ),
      subtitle: Text(
        meta,
        maxLines: 2,
        overflow: TextOverflow.ellipsis,
        style: theme.textTheme.bodySmall?.copyWith(
          color: theme.colorScheme.onSurfaceVariant,
        ),
      ),
      trailing: busy
          ? const SizedBox(
              width: 20,
              height: 20,
              child: CircularProgressIndicator(strokeWidth: 2),
            )
          : FilledButton.tonal(
              key: ValueKey('download-station-bank-${file.id}'),
              onPressed: onPressed,
              child: Text(tr('下载')),
            ),
    );
  }
}

/// 顶部装饰：状态栏到标题卡下方铺一层主题色渐变，右上、左上各一枚柔光圆。
class _HeaderBackdrop extends StatelessWidget {
  const _HeaderBackdrop();

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return CustomPaint(
      painter: _BackdropPainter(
        tint: theme.colorScheme.primary,
        top: MediaQuery.paddingOf(context).top + kToolbarHeight,
        dark: theme.brightness == Brightness.dark,
      ),
    );
  }
}

class _BackdropPainter extends CustomPainter {
  const _BackdropPainter({
    required this.tint,
    required this.top,
    required this.dark,
  });

  final Color tint;
  final double top;
  final bool dark;

  @override
  void paint(Canvas canvas, Size size) {
    final fadeEnd = top + 104;
    canvas.drawRect(
      Rect.fromLTWH(0, 0, size.width, fadeEnd),
      Paint()
        ..shader = LinearGradient(
          colors: <Color>[
            tint.withOpacity(dark ? 0.30 : 0.22),
            tint.withOpacity(0),
          ],
        ).createShader(Rect.fromLTWH(0, 0, 0, fadeEnd)),
    );
    void glow(Offset center, double radius, double alpha) {
      canvas.drawCircle(
        center,
        radius,
        Paint()
          ..shader = RadialGradient(colors: <Color>[
            tint.withOpacity(alpha),
            tint.withOpacity(0),
          ]).createShader(Rect.fromCircle(center: center, radius: radius)),
      );
    }

    glow(Offset(size.width * 0.9, top * 0.5), 78, dark ? 0.20 : 0.15);
    glow(Offset(size.width * 0.06, top + 58), 48, dark ? 0.14 : 0.10);
  }

  @override
  bool shouldRepaint(_BackdropPainter old) =>
      old.tint != tint || old.top != top || old.dark != dark;
}
