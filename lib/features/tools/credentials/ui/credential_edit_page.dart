import 'package:flutter/material.dart';

import '../../../../core/settings/tool_texts.dart';
import '../../../../core/widgets/app_widgets.dart';
import '../../../../core/widgets/mini_segmented.dart';
import '../data/credential_models.dart';
import '../data/credential_repository.dart';
import '../logic/credential_rules.dart';

/// 新增 / 编辑证件记录。
class CredentialEditPage extends StatefulWidget {
  const CredentialEditPage({
    super.key,
    this.repo,
    this.existing,
    this.saver,
    this.deleter,
    this.today,
  });

  final CredentialRepository? repo;
  final Credential? existing;

  /// 测试注入：替换持久化动作。
  final Future<void> Function(CredentialInput input)? saver;

  /// 测试注入：替换删除动作；默认直接调用仓库删除。
  final Future<void> Function(Credential existing)? deleter;

  /// 测试注入：固定「今天」用于校验与日期上限。
  final DateTime? today;

  @override
  State<CredentialEditPage> createState() => _CredentialEditPageState();
}

class _CredentialEditPageState extends State<CredentialEditPage> {
  late final TextEditingController _name;
  late final TextEditingController _level;
  late final TextEditingController _honorType;
  late final TextEditingController _acquiredAt;
  late final TextEditingController _validityValue;
  late final TextEditingController _expiresAt;
  late final TextEditingController _notes;

  late CredentialCategory _category;
  CredentialOwnership? _ownership;
  ValidityUnit? _validityUnit;
  bool _saving = false;
  bool _deleting = false;

  DateTime get _today => widget.today ?? DateTime.now();

  @override
  void initState() {
    super.initState();
    final existing = widget.existing;
    _category = existing?.category ?? CredentialCategory.certificate;
    _ownership = existing?.ownership;
    _validityUnit = existing?.validityUnit ?? ValidityUnit.year;
    _name = TextEditingController(text: existing?.name ?? '');
    _level = TextEditingController(text: existing?.level ?? '');
    _honorType = TextEditingController(text: existing?.honorType ?? '');
    _acquiredAt = TextEditingController(
      text: existing?.acquiredAt ?? formatCredentialDate(_today),
    );
    _validityValue = TextEditingController(text: existing?.validityValue ?? '');
    _expiresAt = TextEditingController(text: existing?.expiresAt ?? '');
    _notes = TextEditingController(text: existing?.notes ?? '');
  }

  @override
  void dispose() {
    _name.dispose();
    _level.dispose();
    _honorType.dispose();
    _acquiredAt.dispose();
    _validityValue.dispose();
    _expiresAt.dispose();
    _notes.dispose();
    super.dispose();
  }

  CredentialInput get _input => CredentialInput(
        category: _category,
        name: _name.text,
        level: _level.text.isEmpty ? null : _level.text,
        honorType: _honorType.text.isEmpty ? null : _honorType.text,
        ownership: _ownership,
        acquiredAt: _acquiredAt.text,
        expiresAt: _expiresAt.text.isEmpty ? null : _expiresAt.text,
        validityValue: _validityValue.text.isEmpty ? null : _validityValue.text,
        validityUnit: _validityValue.text.isEmpty ? null : _validityUnit,
        notes: _notes.text,
      );

  void _syncExpiryFromValidity([String? _]) {
    final computed = computeExpiryFromValidity(
      _acquiredAt.text,
      _validityValue.text.isEmpty ? null : _validityValue.text,
      _validityUnit,
    );
    if (computed == null) {
      _expiresAt.clear();
      return;
    }
    _expiresAt.text = computed;
  }

  Future<void> _pickDate(
    TextEditingController controller, {
    bool limitToToday = false,
  }) async {
    final initial = parseCredentialDate(controller.text) ?? _today;
    final picked = await showDatePicker(
      context: context,
      initialDate: initial,
      firstDate: DateTime(1),
      lastDate: limitToToday ? _today : DateTime(2100, 12, 31),
    );
    if (picked == null || !mounted) return;
    final text = formatCredentialDate(picked);
    if (controller == _acquiredAt) {
      _acquiredAt.text = text;
      _syncExpiryFromValidity();
    } else {
      _expiresAt.text = text;
      _validityValue.clear();
      setState(() => _validityUnit = null);
    }
  }

  Widget _dateField({
    required TextEditingController controller,
    required String label,
    required Key key,
    bool limitToToday = false,
  }) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: TextField(
        key: key,
        controller: controller,
        readOnly: true,
        onTap: () => _pickDate(controller, limitToToday: limitToToday),
        decoration: InputDecoration(
          labelText: label,
          hintText: 'YYYY-MM-DD',
          suffixIcon: const Icon(Icons.calendar_today_outlined, size: 18),
          border: const OutlineInputBorder(),
        ),
      ),
    );
  }

  Future<void> _save() async {
    final input = normalizeCredentialInput(_input);
    final error = validateCredentialInput(input, today: _today);
    if (error != null) {
      showToast(context, error);
      return;
    }
    setState(() => _saving = true);
    try {
      final saver = widget.saver;
      if (saver != null) {
        await saver(input);
      } else {
        final repo = widget.repo;
        if (repo == null) throw StateError('缺少证件仓库');
        final existing = widget.existing;
        if (existing == null) {
          await repo.create(input, now: _today);
        } else {
          await repo.update(existing.id, input, now: _today);
        }
      }
      if (!mounted) return;
      Navigator.of(context).pop(true);
    } catch (e) {
      if (mounted) showToast(context, '${tr('保存失败')}：$e');
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _delete() async {
    final existing = widget.existing;
    if (existing == null) return;
    final ok = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(tr('删除记录')),
        content: Text(trf('确定删除「{name}」？删除后无法恢复。', {
          'name': existing.name,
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
    if (ok != true || !mounted) return;
    setState(() => _deleting = true);
    try {
      final deleter = widget.deleter;
      if (deleter != null) {
        await deleter(existing);
      } else {
        final repo = widget.repo;
        if (repo == null) throw StateError('缺少证件仓库');
        await repo.delete(existing.id);
      }
      if (!mounted) return;
      Navigator.of(context).pop(true);
    } catch (e) {
      if (mounted) showToast(context, '${tr('删除失败')}：$e');
    } finally {
      if (mounted) setState(() => _deleting = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final expirable = _category.hasExpiry;
    final honor = _category == CredentialCategory.honor;
    return Scaffold(
      appBar: AppBar(title: Text(widget.existing == null ? tr('新增记录') : tr('编辑记录'))),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 24),
        children: <Widget>[
          SectionCard(
            title: tr('基本信息'),
            dense: true,
            children: <Widget>[
              MiniSegmented<CredentialCategory>(
                key: const ValueKey('credential-edit-category'),
                expanded: true,
                options: CredentialCategory.values
                    .map(
                      (category) => MiniSegmentedOption<CredentialCategory>(
                        value: category,
                        label: tr(category.label),
                        key: ValueKey('credential-edit-category-${category.key}'),
                      ),
                    )
                    .toList(),
                selected: _category,
                onChanged: (value) => setState(() => _category = value),
              ),
              const SizedBox(height: 12),
              TextField(
                key: const ValueKey('credential-edit-name'),
                controller: _name,
                decoration: InputDecoration(
                  labelText: tr('名称'),
                  border: const OutlineInputBorder(),
                ),
              ),
              const SizedBox(height: 12),
              TextField(
                key: const ValueKey('credential-edit-level'),
                controller: _level,
                decoration: InputDecoration(
                  labelText: tr('级别'),
                  border: const OutlineInputBorder(),
                ),
              ),
              if (honor) ...<Widget>[
                const SizedBox(height: 12),
                TextField(
                  key: const ValueKey('credential-edit-honor-type'),
                  controller: _honorType,
                  decoration: InputDecoration(
                    labelText: tr('荣誉类型'),
                    border: const OutlineInputBorder(),
                  ),
                ),
                const SizedBox(height: 12),
                Align(
                  alignment: Alignment.centerLeft,
                  child: MiniSegmented<CredentialOwnership>(
                    key: const ValueKey('credential-edit-ownership'),
                    options: CredentialOwnership.values
                        .map(
                          (value) => MiniSegmentedOption<CredentialOwnership>(
                            value: value,
                            label: tr(value.label),
                            key: ValueKey('credential-edit-ownership-${value.key}'),
                          ),
                        )
                        .toList(),
                    selected: _ownership ?? CredentialOwnership.individual,
                    onChanged: (value) => setState(() => _ownership = value),
                  ),
                ),
              ],
              const SizedBox(height: 12),
              _dateField(
                controller: _acquiredAt,
                label: tr('获取日期'),
                key: const ValueKey('credential-edit-acquired'),
                limitToToday: true,
              ),
            ],
          ),
          const SizedBox(height: 12),
          if (expirable)
            SectionCard(
              title: tr('有效期'),
              dense: true,
              children: <Widget>[
                Row(
                  children: <Widget>[
                    Expanded(
                      child: TextField(
                        key: const ValueKey('credential-edit-validity'),
                        controller: _validityValue,
                        keyboardType: const TextInputType.numberWithOptions(decimal: true),
                        onChanged: _syncExpiryFromValidity,
                        decoration: InputDecoration(
                          labelText: tr('期限'),
                          hintText: tr('例 2.5'),
                          border: const OutlineInputBorder(),
                        ),
                      ),
                    ),
                    const SizedBox(width: 10),
                    SizedBox(
                      width: 78,
                      child: MiniSegmented<ValidityUnit>(
                        key: const ValueKey('credential-edit-validity-unit'),
                        options: ValidityUnit.values
                            .map(
                              (unit) => MiniSegmentedOption<ValidityUnit>(
                                value: unit,
                                label: tr(unit.label),
                                key: ValueKey('credential-edit-unit-${unit.key}'),
                              ),
                            )
                            .toList(),
                        selected: _validityUnit ?? ValidityUnit.year,
                        onChanged: (value) {
                          setState(() => _validityUnit = value);
                          _syncExpiryFromValidity();
                        },
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                _dateField(
                  controller: _expiresAt,
                  label: tr('有效期至'),
                  key: const ValueKey('credential-edit-expires'),
                ),
                SmallHint(text: tr('留空表示长期有效；手填到期日会清除上面的期限')),
              ],
            ),
          const SizedBox(height: 12),
          SectionCard(
            title: tr('备注'),
            dense: true,
            children: <Widget>[
              TextField(
                key: const ValueKey('credential-edit-notes'),
                controller: _notes,
                maxLines: 3,
                decoration: InputDecoration(
                  hintText: tr('可记录证书编号、颁发机构等'),
                  border: const OutlineInputBorder(),
                ),
              ),
            ],
          ),
        ],
      ),
      bottomNavigationBar: SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
          child: Row(
            children: <Widget>[
              Expanded(
                child: FilledButton.icon(
                  key: const ValueKey('credential-edit-save'),
                  icon: const Icon(Icons.save_outlined),
                  label: Text(tr('保存')),
                  onPressed: _saving || _deleting ? null : _save,
                ),
              ),
              if (widget.existing != null) ...<Widget>[
                const SizedBox(width: 12),
                FilledButton.icon(
                  key: const ValueKey('credential-edit-delete'),
                  icon: const Icon(Icons.delete_outline),
                  label: Text(tr('删除')),
                  style: FilledButton.styleFrom(
                    backgroundColor: Theme.of(context).colorScheme.error,
                    foregroundColor: Theme.of(context).colorScheme.onError,
                  ),
                  onPressed: _saving || _deleting ? null : _delete,
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}
