import 'package:flutter/material.dart';

/// 文件类型图标映射：按扩展名给出图标与语义色，全站共用一套规则。
///
/// 文本阅读器、用户存储空间等列表都用它，避免同一份文件在不同页面显示
/// 不同图标。图片档用固定的青绿色，其余按主题色取色，跟随明暗与换色。

IconData fileTypeIcon(String extension, {bool isImage = false}) {
  if (isImage) return Icons.image_outlined;
  return switch (extension.toLowerCase()) {
    'json' => Icons.data_object,
    'md' || 'markdown' => Icons.article_outlined,
    'html' || 'htm' => Icons.html,
    'xls' || 'xlsx' || 'xlsm' || 'csv' || 'tsv' => Icons.table_chart_outlined,
    'txt' ||
    'text' ||
    'log' ||
    'xml' ||
    'yaml' ||
    'yml' =>
      Icons.description_outlined,
    _ => Icons.insert_drive_file_outlined,
  };
}

Color fileTypeTone(String extension, ColorScheme scheme,
    {bool isImage = false}) {
  if (isImage) return Colors.teal;
  return switch (extension.toLowerCase()) {
    'json' => scheme.tertiary,
    'md' || 'markdown' => scheme.primary,
    'html' || 'htm' => scheme.error,
    'xls' || 'xlsx' || 'xlsm' || 'csv' || 'tsv' => Colors.indigo,
    'txt' || 'text' || 'log' || 'xml' || 'yaml' || 'yml' => scheme.secondary,
    _ => Colors.deepOrange,
  };
}

/// 带浅色底衬的文件类型图标，用于用户存储空间的紧凑列表。
class FileTypeIcon extends StatelessWidget {
  const FileTypeIcon({
    super.key,
    required this.extension,
    this.isImage = false,
    this.size = 34,
  });

  final String extension;
  final bool isImage;
  final double size;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final tone = fileTypeTone(extension, scheme, isImage: isImage);
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        color: tone.withOpacity(0.12),
        borderRadius: BorderRadius.circular(9),
      ),
      child: Icon(
        fileTypeIcon(extension, isImage: isImage),
        size: size * 0.56,
        color: tone,
      ),
    );
  }
}
