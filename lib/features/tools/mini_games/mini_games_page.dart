import 'package:flutter/material.dart';

import '../../../core/settings/tool_texts.dart';
import '../../../core/storage/local_store.dart';
import '../chess/chess_page.dart';

/// 一个小游戏：id 稳定，页面由 [builder] 现场创建。
///
/// 新增游戏只需在 [MiniGameRegistry.available] 里追加一条定义，用户即可在
/// 页面右上角「管理游戏」里勾选启用，无需改动总览或路由。
class MiniGameDefinition {
  const MiniGameDefinition({
    required this.id,
    required this.name,
    required this.icon,
    required this.builder,
    this.description = '',
    this.color = const Color(0xFFB5533C),
  });

  final String id;
  final String name;
  final IconData icon;
  final WidgetBuilder builder;
  final String description;
  final Color color;
}

class MiniGameRegistry {
  MiniGameRegistry._();

  static const String _enabledKey = 'mini_games_enabled';

  /// 可添加的游戏清单。以后新增小游戏在这里加一行即可。
  static const List<MiniGameDefinition> available = <MiniGameDefinition>[
    MiniGameDefinition(
      id: 'chess',
      name: '象棋',
      icon: Icons.grid_on_outlined,
      description: '中国象棋与揭棋 · 双人 / 电脑三档难度',
      color: Color(0xFFB5533C),
      builder: _buildChess,
    ),
  ];

  static Widget _buildChess(_) => const ChessPage();

  /// 默认启用全部内置游戏；用户存下的空列表表示「一个都不显示」。
  static Future<List<String>> loadEnabledIds() async {
    try {
      final json = await LocalStore.readMap(_enabledKey);
      final raw = json?['ids'];
      if (raw == null) return available.map((g) => g.id).toList();
      final selected = (raw as List<dynamic>).whereType<String>().toList();
      return available
          .map((g) => g.id)
          .where((id) => selected.contains(id))
          .toList();
    } catch (_) {
      return available.map((g) => g.id).toList();
    }
  }

  static Future<void> saveEnabledIds(List<String> ids) =>
      LocalStore.writeMap(_enabledKey, {'ids': ids});
}

/// 小游戏容器：每款游戏是一张卡片，点击单独进入；末尾卡片可继续添加游戏。
class MiniGamesPage extends StatefulWidget {
  const MiniGamesPage({super.key});

  @override
  State<MiniGamesPage> createState() => _MiniGamesPageState();
}

class _MiniGamesPageState extends State<MiniGamesPage> {
  List<MiniGameDefinition> _games = const <MiniGameDefinition>[];
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final ids = await MiniGameRegistry.loadEnabledIds();
    if (!mounted) return;
    setState(() {
      _games =
          MiniGameRegistry.available.where((g) => ids.contains(g.id)).toList();
      _loading = false;
    });
  }

  Future<void> _open(MiniGameDefinition game) async {
    await Navigator.of(context).push<void>(
      MaterialPageRoute<void>(builder: game.builder),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Text(tr('小游戏')),
        actions: <Widget>[
          IconButton(
            key: const ValueKey('mini-games-manage'),
            tooltip: tr('管理游戏'),
            icon: const Icon(Icons.add_circle_outline, size: 20),
            onPressed: _manage,
          ),
        ],
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : GridView.count(
              padding: const EdgeInsets.fromLTRB(12, 12, 12, 24),
              crossAxisCount: 2,
              mainAxisSpacing: 10,
              crossAxisSpacing: 10,
              childAspectRatio: 1.35,
              children: <Widget>[
                for (final game in _games) _gameCard(game),
                _addCard(),
              ],
            ),
    );
  }

  Widget _gameCard(MiniGameDefinition game) {
    return InkWell(
      key: ValueKey('mini-game-card-${game.id}'),
      borderRadius: BorderRadius.circular(14),
      onTap: () => _open(game),
      child: Container(
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(14),
          gradient: LinearGradient(
            colors: <Color>[
              game.color.withOpacity(0.22),
              game.color.withOpacity(0.07),
            ],
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
          ),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Icon(game.icon, size: 26, color: game.color),
            const Spacer(),
            Text(
              tr(game.name),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w700),
            ),
            const SizedBox(height: 3),
            Text(
              tr(game.description),
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 10.5,
                color: Theme.of(context).colorScheme.onSurfaceVariant,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _addCard() {
    return InkWell(
      key: const ValueKey('mini-game-add-card'),
      borderRadius: BorderRadius.circular(14),
      onTap: _manage,
      child: Container(
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(14),
          border: Border.all(
            color: Theme.of(context).colorScheme.outlineVariant,
            width: 1.2,
          ),
        ),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: <Widget>[
            Icon(
              Icons.add,
              size: 26,
              color: Theme.of(context).colorScheme.onSurfaceVariant,
            ),
            const SizedBox(height: 6),
            Text(
              tr('添加游戏'),
              style: TextStyle(
                fontSize: 13,
                color: Theme.of(context).colorScheme.onSurfaceVariant,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _manage() async {
    final ids = await showDialog<List<String>>(
      context: context,
      builder: (context) => _GamePicker(
        initial: _games.map((g) => g.id).toList(),
      ),
    );
    if (ids == null || !mounted) return;
    final next =
        MiniGameRegistry.available.where((g) => ids.contains(g.id)).toList();
    await MiniGameRegistry.saveEnabledIds(next.map((g) => g.id).toList());
    if (!mounted) return;
    setState(() => _games = next);
  }
}

/// 游戏勾选弹窗：控制器与勾选集合由自己的 State 持有，至少保留一个游戏。
class _GamePicker extends StatefulWidget {
  const _GamePicker({required this.initial});

  final List<String> initial;

  @override
  State<_GamePicker> createState() => _GamePickerState();
}

class _GamePickerState extends State<_GamePicker> {
  late final Set<String> _selected = widget.initial.toSet();

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text(tr('管理游戏')),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            for (final game in MiniGameRegistry.available)
              CheckboxListTile(
                key: ValueKey('mini-game-check-${game.id}'),
                value: _selected.contains(game.id),
                title: Text(tr(game.name)),
                subtitle: game.description.isEmpty
                    ? null
                    : Text(tr(game.description)),
                secondary: Icon(game.icon, size: 20),
                dense: true,
                onChanged: (value) => setState(() {
                  if (value == true) {
                    _selected.add(game.id);
                  } else if (_selected.length > 1) {
                    _selected.remove(game.id);
                  }
                }),
              ),
          ],
        ),
      ),
      actions: <Widget>[
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: Text(tr('取消')),
        ),
        FilledButton(
          key: const ValueKey('mini-game-picker-confirm'),
          onPressed: () => Navigator.of(context).pop(_selected.toList()),
          child: Text(tr('保存')),
        ),
      ],
    );
  }
}
