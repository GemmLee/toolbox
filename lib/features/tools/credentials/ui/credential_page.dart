import 'dart:async';

import 'package:flutter/material.dart';

import '../../../../core/settings/tool_texts.dart';
import '../../../../core/widgets/app_widgets.dart';
import '../../../../core/widgets/mini_segmented.dart';
import '../data/credential_models.dart';
import '../data/credential_repository.dart';
import '../logic/credential_preferences.dart';
import '../logic/credential_rules.dart';
import 'credential_backup_page.dart';
import 'credential_edit_page.dart';
import 'credential_services.dart';

/// 证件与资格首页：银行卡式列表，类别筛选 / 搜索 / 排序 / 备份。
class CredentialPage extends StatefulWidget {
  const CredentialPage({super.key});

  @override
  State<CredentialPage> createState() => _CredentialPageState();
}

class _CredentialPageState extends State<CredentialPage> {
  final TextEditingController _searchInput = TextEditingController();
  Timer? _debounce;

  CredentialRepository? _repo;
  CredentialPreferences _prefs = const CredentialPreferences();
  List<Credential> _all = const <Credential>[];
  String _search = '';
  CredentialCategory? _filter;
  bool _loading = true;
  Object? _error;

  @override
  void initState() {
    super.initState();
    _searchInput.addListener(_onSearchChanged);
    _reload();
  }

  @override
  void dispose() {
    _debounce?.cancel();
    _searchInput
      ..removeListener(_onSearchChanged)
      ..dispose();
    super.dispose();
  }

  void _onSearchChanged() {
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 250), () {
      if (!mounted) return;
      setState(() => _search = _searchInput.text.trim());
    });
  }

  Future<void> _reload() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final repo = await CredentialServices.repo();
      final prefs = await CredentialPreferences.read();
      final items = await repo.list();
      if (!mounted) return;
      setState(() {
        _repo = repo;
        _prefs = prefs;
        _all = items;
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = e;
        _loading = false;
      });
    }
  }

  List<Credential> get _visible {
    var items = _all;
    if (_filter != null) {
      items = items.where((item) => item.category == _filter).toList();
    }
    final keyword = _search.toLowerCase();
    if (keyword.isNotEmpty) {
      items = items.where((item) {
        return <String?>[
          item.name,
          item.level,
          item.honorType,
          item.notes,
        ].any((value) => value?.toLowerCase().contains(keyword) ?? false);
      }).toList();
    }
    return sortCredentials(items, _prefs);
  }

  Future<void> _setSort(CredentialSortMode mode) async {
    var prefs = _prefs;
    if (mode == _prefs.sortMode && mode != CredentialSortMode.custom) {
      final direction = _prefs.direction == CredentialSortDirection.desc
          ? CredentialSortDirection.asc
          : CredentialSortDirection.desc;
      prefs = prefs.copyWith(direction: direction);
    } else {
      prefs = prefs.copyWith(sortMode: mode);
    }
    await prefs.save();
    if (mounted) setState(() => _prefs = prefs);
  }

  Future<void> _setColor(Credential credential) async {
    final current = _prefs.colors[credential.id];
    final index = CredentialCardColor.values.indexWhere((color) => color.key == current);
    final next = CredentialCardColor.values[(index + 1) % CredentialCardColor.values.length];
    final colors = Map<int, String>.from(_prefs.colors)
      ..[credential.id] = next.key;
    final prefs = _prefs.copyWith(colors: colors);
    await prefs.save();
    if (mounted) setState(() => _prefs = prefs);
  }

  Future<void> _reorder(int oldIndex, int newIndex) async {
    final items = _visible;
    final moved = items.removeAt(oldIndex);
    if (newIndex > oldIndex) newIndex--;
    items.insert(newIndex, moved);
    final prefs = _prefs.copyWith(order: items.map((e) => e.id).toList());
    await prefs.save();
    if (mounted) setState(() => _prefs = prefs);
  }

  Future<void> _openEditor(Credential? credential) async {
    final repo = _repo;
    if (repo == null) return;
    final saved = await Navigator.of(context).push<bool>(
      MaterialPageRoute<bool>(
        builder: (context) => CredentialEditPage(
          repo: repo,
          existing: credential,
        ),
      ),
    );
    if (saved == true) await _reload();
  }

  Future<void> _delete(Credential credential) async {
    final repo = _repo;
    if (repo == null) return;
    final ok = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(tr('删除记录')),
        content: Text(trf('确定删除「{name}」？删除后无法恢复。', {
          'name': credential.name,
        })),
        actions: <Widget>[
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: Text(tr('取消')),
          ),
          FilledButton(
            key: const ValueKey('credential-delete-confirm'),
            onPressed: () => Navigator.of(context).pop(true),
            child: Text(tr('删除')),
          ),
        ],
      ),
    );
    if (ok != true) return;
    await repo.delete(credential.id);
    final prefs = _prefs.without(credential.id);
    await prefs.save();
    if (!mounted) return;
    setState(() {
      _prefs = prefs;
      _all = _all.where((item) => item.id != credential.id).toList();
    });
    showToast(context, tr('已删除'));
  }

  @override
  Widget build(BuildContext context) {
    final visible = _visible;
    final now = DateTime.now();
    final expiring = _all.where((item) {
      final state = credentialExpiryOf(item.category, item.expiresAt, today: now).state;
      return state == CredentialExpiryState.expiring ||
          state == CredentialExpiryState.today;
    }).length;
    final expired = _all.where((item) {
      return credentialExpiryOf(item.category, item.expiresAt, today: now).state ==
          CredentialExpiryState.expired;
    }).length;

    return Scaffold(
      appBar: AppBar(
        title: Text(tr('证件与资格')),
        actions: <Widget>[
          IconButton(
            key: const ValueKey('credential-backup'),
            tooltip: tr('备份恢复'),
            icon: const Icon(Icons.backup_outlined),
            onPressed: _repo == null
                ? null
                : () async {
                    final restored = await Navigator.of(context).push<bool>(
                      MaterialPageRoute<bool>(
                        builder: (context) => CredentialBackupPage(repo: _repo!),
                      ),
                    );
                    if (restored == true) await _reload();
                  },
          ),
        ],
      ),
      floatingActionButton: FloatingActionButton(
        key: const ValueKey('credential-add'),
        onPressed: () => _openEditor(null),
        child: const Icon(Icons.add),
      ),
      body: _buildBody(visible, expiring, expired),
    );
  }

  Widget _buildBody(List<Credential> visible, int expiring, int expired) {
    if (_loading) return const Center(child: CircularProgressIndicator());
    if (_error != null) {
      return EmptyState(
        icon: Icons.error_outline,
        title: tr('加载失败'),
        text: '$_error',
        action: FilledButton(
          onPressed: _reload,
          child: Text(tr('重试')),
        ),
      );
    }
    return Column(
      children: <Widget>[
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
          child: TextField(
            key: const ValueKey('credential-search'),
            controller: _searchInput,
            decoration: InputDecoration(
              hintText: tr('搜索名称、级别、类型或备注'),
              prefixIcon: const Icon(Icons.search),
              isDense: true,
              border: const OutlineInputBorder(),
            ),
          ),
        ),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(
              children: [
                MiniSegmented<CredentialCategory?>(
                  key: const ValueKey('credential-filter'),
                  expanded: false,
                  options: <MiniSegmentedOption<CredentialCategory?>>[
                    MiniSegmentedOption(value: null, label: tr('全部'), key: const ValueKey('credential-filter-all')),
                    ...CredentialCategory.values.map(
                      (category) => MiniSegmentedOption<CredentialCategory?>(
                        value: category,
                        label: tr(category.label),
                        key: ValueKey('credential-filter-${category.key}'),
                      ),
                    ),
                  ],
                  selected: _filter,
                  onChanged: (value) => setState(() => _filter = value),
                ),
              ],
            ),
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 4),
          child: Row(
            children: <Widget>[
              MiniSegmented<CredentialSortMode>(
                key: const ValueKey('credential-sort'),
                options: CredentialSortMode.values
                    .map(
                      (mode) => MiniSegmentedOption<CredentialSortMode>(
                        value: mode,
                        label: tr(mode.label),
                        key: ValueKey('credential-sort-${mode.key}'),
                      ),
                    )
                    .toList(),
                selected: _prefs.sortMode,
                onChanged: _setSort,
              ),
              if (_prefs.sortMode != CredentialSortMode.custom)
                IconButton(
                  key: const ValueKey('credential-sort-direction'),
                  tooltip: _prefs.direction == CredentialSortDirection.desc ? tr('降序') : tr('升序'),
                  icon: Icon(
                    _prefs.direction == CredentialSortDirection.desc
                        ? Icons.arrow_downward
                        : Icons.arrow_upward,
                    size: 18,
                  ),
                  onPressed: () => _setSort(_prefs.sortMode),
                ),
              const Spacer(),
              Text(
                trf('{n} 条', {'n': '${visible.length}'}),
                style: Theme.of(context).textTheme.bodySmall,
              ),
            ],
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
          child: Row(
            children: <Widget>[
              Expanded(
                child: MetricTile(
                  value: '$expiring',
                  label: tr('即将到期'),
                  compact: true,
                  labelFirst: true,
                  valueColor: expiring > 0 ? Colors.orange : null,
                ),
              ),
              Expanded(
                child: MetricTile(
                  value: '$expired',
                  label: tr('已逾期'),
                  compact: true,
                  labelFirst: true,
                  valueColor: expired > 0 ? Theme.of(context).colorScheme.error : null,
                ),
              ),
              Expanded(
                child: MetricTile(
                  value: '${_all.length}',
                  label: tr('总计'),
                  compact: true,
                  labelFirst: true,
                ),
              ),
            ],
          ),
        ),
        Expanded(
          child: visible.isEmpty
              ? EmptyState(
                  icon: _all.isEmpty ? Icons.credit_card_outlined : Icons.search_off,
                  title: _all.isEmpty ? tr('暂无证件与资格记录') : tr('未找到匹配记录'),
                  text: tr('点右下角加号新增一条记录'),
                )
              : _buildList(visible),
        ),
      ],
    );
  }

  Widget _buildList(List<Credential> visible) {
    final reorderable = _prefs.sortMode == CredentialSortMode.custom;
    Widget itemBuilder(BuildContext context, int index) {
      final credential = visible[index];
      return _CredentialCard(
        key: ValueKey('credential-card-${credential.id}'),
        credential: credential,
        color: _prefs.colorOf(credential),
        showDragHandle: reorderable,
        index: index,
        onTap: () => _openEditor(credential),
        onCycleColor: () => _setColor(credential),
        onDelete: () => _delete(credential),
      );
    }
    if (reorderable) {
      return ReorderableListView.builder(
        key: const ValueKey('credential-list'),
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 88),
        itemCount: visible.length,
        itemBuilder: itemBuilder,
        onReorder: _reorder,
      );
    }
    return ListView.builder(
      key: const ValueKey('credential-list'),
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 88),
      itemCount: visible.length,
      itemBuilder: itemBuilder,
    );
  }
}

class _CredentialCard extends StatelessWidget {
  const _CredentialCard({
    super.key,
    required this.credential,
    required this.color,
    required this.showDragHandle,
    required this.index,
    required this.onTap,
    required this.onCycleColor,
    required this.onDelete,
  });

  final Credential credential;
  final CredentialCardColor color;
  final bool showDragHandle;
  final int index;
  final VoidCallback onTap;
  final VoidCallback onCycleColor;
  final VoidCallback onDelete;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final expiry = credentialExpiryOf(credential.category, credential.expiresAt);
    final tone = color.color;
    return Card(
      key: key,
      clipBehavior: Clip.antiAlias,
      margin: const EdgeInsets.only(bottom: 10),
      child: InkWell(
        onTap: onTap,
        child: Container(
          height: 152,
          decoration: BoxDecoration(
            gradient: LinearGradient(
              colors: <Color>[
                tone.withOpacity(0.14),
                tone.withOpacity(0.04),
              ],
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
            ),
          ),
          child: Stack(
            children: <Widget>[
              Positioned(
                left: 0,
                top: 0,
                bottom: 0,
                width: 5,
                child: ColoredBox(color: tone),
              ),
              Positioned(
                right: 0,
                top: 0,
                child: GestureDetector(
                  onTap: onCycleColor,
                  behavior: HitTestBehavior.opaque,
                  child: CustomPaint(
                    size: const Size(54, 46),
                    painter: _CornerPainter(tone),
                  ),
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(18, 12, 12, 12),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Row(
                      children: <Widget>[
                        Text(
                          tr(credential.category.label),
                          style: theme.textTheme.labelSmall?.copyWith(
                            color: tone,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        if (credential.level != null && credential.level!.isNotEmpty) ...[
                          const SizedBox(width: 8),
                          Text(
                            credential.level!,
                            style: theme.textTheme.labelSmall?.copyWith(
                              color: theme.colorScheme.onSurfaceVariant,
                            ),
                          ),
                        ],
                        const Spacer(),
                        if (showDragHandle)
                          ReorderableDragStartListener(
                            index: index,
                            child: Padding(
                              padding: const EdgeInsets.only(right: 48),
                              child: Icon(Icons.drag_indicator,
                                  size: 18, color: theme.colorScheme.outline),
                            ),
                          ),
                        PopupMenuButton<String>(
                          key: ValueKey('credential-card-menu-${credential.id}'),
                          padding: EdgeInsets.zero,
                          icon: const Icon(Icons.more_vert, size: 20),
                          onSelected: (value) {
                            if (value == 'color') onCycleColor();
                            if (value == 'delete') onDelete();
                          },
                          itemBuilder: (context) => <PopupMenuEntry<String>>[
                            PopupMenuItem<String>(
                              value: 'color',
                              child: Text(tr('更换颜色')),
                            ),
                            PopupMenuItem<String>(
                              value: 'delete',
                              child: Text(tr('删除')),
                            ),
                          ],
                        ),
                      ],
                    ),
                    const SizedBox(height: 6),
                    Text(
                      credential.name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.titleMedium?.copyWith(
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      trf('获取 {date}', {'date': credential.acquiredAt}),
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: theme.colorScheme.onSurfaceVariant,
                      ),
                    ),
                    const Spacer(),
                    Row(
                      children: <Widget>[
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                          decoration: BoxDecoration(
                            color: expiry.isUrgent
                                ? (expiry.state == CredentialExpiryState.expired
                                    ? theme.colorScheme.error.withOpacity(0.12)
                                    : Colors.orange.withOpacity(0.14))
                                : theme.colorScheme.surface.withOpacity(0.7),
                            borderRadius: BorderRadius.circular(10),
                          ),
                          child: Text(
                            expiry.text,
                            style: theme.textTheme.labelSmall?.copyWith(
                              color: expiry.state == CredentialExpiryState.expired
                                  ? theme.colorScheme.error
                                  : expiry.isUrgent
                                      ? Colors.orange.shade800
                                      : theme.colorScheme.onSurfaceVariant,
                              fontWeight: expiry.isUrgent ? FontWeight.w700 : null,
                            ),
                          ),
                        ),
                        if (credential.expiresAt != null && credential.category.hasExpiry) ...[
                          const SizedBox(width: 8),
                          Text(
                            credential.expiresAt!,
                            style: theme.textTheme.labelSmall?.copyWith(
                              color: theme.colorScheme.onSurfaceVariant,
                            ),
                          ),
                        ],
                      ],
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _CornerPainter extends CustomPainter {
  const _CornerPainter(this.color);

  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final path = Path()
      ..moveTo(0, 0)
      ..lineTo(size.width, 0)
      ..lineTo(size.width, size.height)
      ..close();
    canvas.drawPath(path, Paint()..color = color.withOpacity(0.55));
  }

  @override
  bool shouldRepaint(_CornerPainter oldDelegate) => oldDelegate.color != color;
}
