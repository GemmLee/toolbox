import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:toolbox/core/widgets/file_type_icon.dart';

void main() {
  const scheme = ColorScheme.light();

  test('文件类型图标按扩展名区分，同类格式共用图标', () {
    expect(fileTypeIcon('json'), Icons.data_object);
    expect(fileTypeIcon('md'), fileTypeIcon('markdown'));
    expect(fileTypeIcon('html'), fileTypeIcon('htm'));
    expect(fileTypeIcon('xlsx'), fileTypeIcon('csv'));
    expect(fileTypeIcon('txt'), isNot(fileTypeIcon('json')));
    expect(fileTypeIcon('bin'), Icons.insert_drive_file_outlined);
    expect(fileTypeIcon('png', isImage: true), Icons.image_outlined);
  });

  test('扩展名大小写不敏感，颜色取自主题', () {
    expect(fileTypeIcon('JSON'), fileTypeIcon('json'));
    expect(fileTypeTone('json', scheme), scheme.tertiary);
    expect(fileTypeTone('md', scheme), scheme.primary);
    expect(fileTypeTone('html', scheme), scheme.error);
    expect(fileTypeTone('png', scheme, isImage: true), Colors.teal);
  });
}
