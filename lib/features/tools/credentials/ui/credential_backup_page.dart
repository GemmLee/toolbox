import 'dart:convert';
import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';

import '../../../../core/settings/tool_texts.dart';
import '../../../../core/storage/app_files.dart';
import '../../../../core/storage/store_picker.dart';
import '../../../../core/widgets/app_widgets.dart';
import '../data/credential_backup_repository.dart';
import '../data/credential_repository.dart';

/// 证件与资格的备份导出 / 覆盖恢复。
class CredentialBackupPage extends StatefulWidget {
  const CredentialBackupPage({
    super.key,
    required this.repo,
    this.onRestored,
  });

  final CredentialRepository repo;
  final VoidCallback? onRestored;

  @override
  State<CredentialBackupPage> createState() => _CredentialBackupPageState();
}

class _CredentialBackupPageState extends State<CredentialBackupPage> {
  CredentialBackupRepository get _backup => CredentialBackupRepository(widget.repo.db);

  bool _busy = false;
  String? _lastPath;

  Future<void> _export() async {
    setState(() => _busy = true);
    try {
      final data = await _backup.export();
      final stamp = DateTime.now();
      final name = '证件与资格备份-${stamp.year}'
          '${stamp.month.toString().padLeft(2, '0')}'
          '${stamp.day.toString().padLeft(2, '0')}-'
          '${stamp.hour.toString().padLeft(2, '0')}'
          '${stamp.minute.toString().padLeft(2, '0')}.json';
      final file = await AppStore.saveText(
        category: AppStoreCategory.other,
        name: name,
        content: CredentialBackupRepository.encode(data),
      );
      if (!mounted) return;
      setState(() => _lastPath = file.path);
      showToast(context, trf('备份已保存到存储空间：{n}', {'n': file.name}));
    } catch (e) {
      if (mounted) showToast(context, '${tr('导出失败')}：$e');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<String?> _readText() async {
    final source = await showModalBottomSheet<String>(
      context: context,
      showDragHandle: true,
      builder: (context) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
              child: Align(
                alignment: Alignment.centerLeft,
                child: Text(tr('选择备份文件'),
                    style: Theme.of(context).textTheme.titleMedium),
              ),
            ),
            ListTile(
              leading: const Icon(Icons.smartphone_outlined),
              title: Text(tr('从手机选择文件')),
              onTap: () => Navigator.of(context).pop('phone'),
            ),
            ListTile(
              leading: const Icon(Icons.folder_open_outlined),
              title: Text(tr('从存储空间选择')),
              onTap: () => Navigator.of(context).pop('store'),
            ),
            const SizedBox(height: 8),
          ],
        ),
      ),
    );
    if (source == null || !mounted) return null;
    if (source == 'store') {
      final stored = await pickStoredFile(
        context,
        extensions: const <String>['json'],
        title: tr('选择备份文件'),
      );
      if (stored == null || !mounted) return null;
      return AppStore.readText(stored);
    }
    final result = await FilePicker.platform.pickFiles(
      type: FileType.custom,
      allowedExtensions: const <String>['json'],
      withData: true,
    );
    final file = result?.files.single;
    if (file == null) return null;
    if (file.bytes != null) return utf8.decode(file.bytes!);
    return File.fromUri(Uri.file(file.path!)).readAsString();
  }

  Future<void> _restore() async {
    String text;
    try {
      final loaded = await _readText();
      if (loaded == null) return;
      text = loaded;
    } catch (e) {
      if (mounted) showToast(context, '${tr('文件读取失败')}：$e');
      return;
    }
    Map<String, dynamic> data;
    try {
      data = CredentialBackupRepository.decode(text);
    } on CredentialBackupError catch (e) {
      if (mounted) showToast(context, '${tr('恢复失败')}：$e');
      return;
    } catch (e) {
      if (mounted) showToast(context, tr('备份文件不是合法 JSON'));
      return;
    }
    if (!mounted) return;
    final ok = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(tr('恢复备份')),
        content: Text(tr('恢复将覆盖当前全部记录，是否继续？')),
        actions: <Widget>[
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: Text(tr('取消')),
          ),
          FilledButton(
            key: const ValueKey('credential-restore-confirm'),
            onPressed: () => Navigator.of(context).pop(true),
            child: Text(tr('覆盖恢复')),
          ),
        ],
      ),
    );
    if (ok != true) return;
    setState(() => _busy = true);
    try {
      final count = await _backup.restore(data);
      if (!mounted) return;
      widget.onRestored?.call();
      showToast(context, trf('已恢复 {n} 条记录', {'n': '$count'}));
      Navigator.of(context).pop(true);
    } on CredentialBackupError catch (e) {
      if (mounted) showToast(context, '${tr('恢复失败')}：$e');
    } catch (e) {
      if (mounted) showToast(context, '${tr('恢复失败')}：$e');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Scaffold(
      appBar: AppBar(title: Text(tr('备份恢复'))),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 24),
        children: <Widget>[
          Card(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: <Widget>[
                  Text(tr('备份'), style: theme.textTheme.titleSmall),
                  const SizedBox(height: 6),
                  SmallHint(
                    text: tr('备份为明文 JSON，包含证件与资格信息，请妥善保管；应用不会上传。'),
                  ),
                  const SizedBox(height: 12),
                  FilledButton.icon(
                    key: const ValueKey('credential-backup-export'),
                    icon: const Icon(Icons.download_outlined),
                    label: Text(tr('导出备份')),
                    onPressed: _busy ? null : _export,
                  ),
                  if (_lastPath != null) ...<Widget>[
                    const SizedBox(height: 8),
                    Row(
                      children: <Widget>[
                        Expanded(
                          child: Text(
                            _lastPath!,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: theme.textTheme.bodySmall,
                          ),
                        ),
                        IconButton(
                          icon: const Icon(Icons.copy_all_outlined),
                          onPressed: () => copyWithToast(context, _lastPath!),
                        ),
                      ],
                    ),
                  ],
                  const SizedBox(height: 12),
                  OutlinedButton.icon(
                    key: const ValueKey('credential-backup-restore'),
                    icon: const Icon(Icons.upload_outlined),
                    label: Text(tr('恢复备份')),
                    onPressed: _busy ? null : _restore,
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}
