import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:toolbox/features/tools/quiz/data/quiz_models.dart';
import 'package:toolbox/features/tools/quiz/logic/quiz_excel_import.dart';
import 'package:toolbox/features/tools/quiz/logic/xls_reader.dart';

import '../../support/test_env.dart';

Uint8List _u16(int value) => Uint8List.fromList(<int>[
      value & 0xFF,
      (value >> 8) & 0xFF,
    ]);

Uint8List _u32(int value) => Uint8List.fromList(<int>[
      value & 0xFF,
      (value >> 8) & 0xFF,
      (value >> 16) & 0xFF,
      (value >> 24) & 0xFF,
    ]);

Uint8List _record(int id, List<int> data) => Uint8List.fromList(<int>[
      ..._u16(id),
      ..._u16(data.length),
      ...data,
    ]);

Uint8List _biffString(String value) {
  final out = BytesBuilder(copy: true)
    ..add(_u16(value.length))
    ..addByte(0x01); // fHighByte：UTF-16LE
  for (final unit in value.codeUnits) {
    out.add(_u16(unit));
  }
  return out.takeBytes();
}

Uint8List _sst(List<String> strings) {
  final out = BytesBuilder(copy: true)
    ..add(_u32(strings.length))
    ..add(_u32(strings.length));
  for (final value in strings) {
    out.add(_biffString(value));
  }
  return out.takeBytes();
}

Uint8List _labelSst(int row, int col, int index) => Uint8List.fromList(<int>[
      ..._u16(row),
      ..._u16(col),
      ..._u16(0),
      ..._u32(index),
    ]);

Uint8List _number(int row, int col, double value) {
  final buffer = ByteData(8)..setFloat64(0, value, Endian.little);
  return Uint8List.fromList(<int>[
    ..._u16(row),
    ..._u16(col),
    ..._u16(0),
    ...buffer.buffer.asUint8List(),
  ]);
}

Uint8List _rk(int row, int col, int value) => Uint8List.fromList(<int>[
      ..._u16(row),
      ..._u16(col),
      ..._u16(0),
      ..._u32(value),
    ]);

int _rkFromDouble(double value, {bool scaled = false}) {
  final buffer = ByteData(8)..setFloat64(0, value, Endian.little);
  final high = buffer.getUint32(4, Endian.little);
  return (high & 0xFFFFFFFC) | (scaled ? 0x01 : 0);
}

void _writeDirectoryEntry(Uint8List bytes, int index, String name, int type,
    int startSector, int size) {
  final view = ByteData.sublistView(bytes);
  final offset = index * 128;
  final utf16 = '$name\u0000';
  for (var i = 0; i < utf16.length; i++) {
    view.setUint16(offset + i * 2, utf16.codeUnitAt(i), Endian.little);
  }
  view.setUint16(offset + 64, utf16.length * 2, Endian.little);
  bytes[offset + 66] = type;
  view.setUint32(offset + 68, 0xFFFFFFFF, Endian.little);
  view.setUint32(offset + 72, 0xFFFFFFFF, Endian.little);
  view.setUint32(offset + 76, index == 0 ? 1 : 0xFFFFFFFF, Endian.little);
  view.setUint32(offset + 116, startSector, Endian.little);
  view.setUint32(offset + 120, size, Endian.little);
  view.setUint32(offset + 124, 0, Endian.little);
}

/// 合成一个 OLE2 复合文档：1 个 FAT 扇区 + 1 个目录扇区 + 8 个 Workbook
/// 扇区（4096 字节，走 FAT 链而非 mini stream）。
Uint8List _ole2(Uint8List workbook) {
  const sector = 512;
  final header = Uint8List(sector);
  header.setRange(0, 8, XlsReader.ole2Signature);
  final hv = ByteData.sublistView(header);
  hv.setUint16(24, 0x003E, Endian.little);
  hv.setUint16(26, 0x0003, Endian.little);
  hv.setUint16(28, 0xFFFE, Endian.little);
  hv.setUint16(30, 9, Endian.little);
  hv.setUint16(32, 6, Endian.little);
  hv.setUint32(44, 1, Endian.little);
  hv.setUint32(48, 1, Endian.little);
  hv.setUint32(56, 4096, Endian.little);
  hv.setUint32(60, 0xFFFFFFFE, Endian.little);
  hv.setUint32(68, 0xFFFFFFFE, Endian.little);
  hv.setUint32(76, 0, Endian.little);
  for (var i = 1; i < 109; i++) {
    hv.setUint32(76 + i * 4, 0xFFFFFFFF, Endian.little);
  }

  final fat = Uint8List(sector);
  final fv = ByteData.sublistView(fat);
  fv.setUint32(0, 0xFFFFFFFD, Endian.little);
  fv.setUint32(4, 0xFFFFFFFE, Endian.little);
  for (var i = 2; i < 9; i++) {
    fv.setUint32(i * 4, i + 1, Endian.little);
  }
  fv.setUint32(9 * 4, 0xFFFFFFFE, Endian.little);
  for (var i = 10; i < 128; i++) {
    fv.setUint32(i * 4, 0xFFFFFFFF, Endian.little);
  }

  final directory = Uint8List(sector);
  _writeDirectoryEntry(directory, 0, 'Root Entry', 5, 0xFFFFFFFE, 0);
  _writeDirectoryEntry(directory, 1, 'Workbook', 2, 2, 4096);

  final stream = BytesBuilder(copy: true)
    ..add(workbook)
    ..add(Uint8List(4096 - workbook.length));
  return Uint8List.fromList(<int>[
    ...header,
    ...fat,
    ...directory,
    ...stream.takeBytes(),
  ]);
}

Uint8List _xlsWithRows(
  List<List<String>> rows, {
  List<Uint8List> extraWorksheetRecords = const <Uint8List>[],
}) {
  final strings = <String>[];
  final indexOf = <String, int>{};
  for (final row in rows) {
    for (final cell in row) {
      if (cell.isEmpty || indexOf.containsKey(cell)) continue;
      indexOf[cell] = strings.length;
      strings.add(cell);
    }
  }

  final stream = BytesBuilder(copy: true)
    ..add(_record(0x0809, <int>[..._u16(0x0600), ..._u16(0x0005)]))
    ..add(_record(0x00FC, _sst(strings)))
    ..add(_record(0x0809, <int>[..._u16(0x0600), ..._u16(0x0010)]));
  for (var r = 0; r < rows.length; r++) {
    for (var c = 0; c < rows[r].length; c++) {
      final value = rows[r][c];
      if (value.isEmpty) continue;
      stream.add(_record(0x00FD, _labelSst(r, c, indexOf[value]!)));
    }
  }
  for (final record in extraWorksheetRecords) {
    stream.add(record);
  }
  stream.add(_record(0x000A, const <int>[]));
  return _ole2(stream.takeBytes());
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() async {
    mockPrefs();
    await useChineseUi();
  });

  group('旧版 xls 读取', () {
    test('识别 OLE2 签名', () {
      expect(XlsReader.looksLikeXls(XlsReader.ole2Signature), isTrue);
      expect(XlsReader.looksLikeXls(<int>[1, 2, 3]), isFalse);
    });

    test('读取 SST + LABELSST 的中文行，并保留空列', () {
      final rows = XlsReader.readRows(_xlsWithRows(<List<String>>[
        <String>['题型', '题干', '选项A', '选项B', '', '答案', '解析'],
        <String>['单选题', '1 + 1 = ?', 'A. 1', 'B. 2', '', 'B', '基础加法'],
      ]));
      expect(rows, hasLength(2));
      expect(rows.first, <String>['题型', '题干', '选项A', '选项B', '', '答案', '解析']);
      expect(rows.last,
          <String>['单选题', '1 + 1 = ?', 'A. 1', 'B. 2', '', 'B', '基础加法']);
    });

    test('读取 NUMBER 与 RK（整数 / 定点小数）', () {
      final rows = XlsReader.readRows(_xlsWithRows(
        <List<String>>[
          <String>['标题', '', '', ''],
        ],
        extraWorksheetRecords: <Uint8List>[
          _record(0x0203, _number(1, 0, 3.5)),
          _record(0x027E, _rk(1, 1, 42 << 2 | 0x02)),
          _record(0x027E, _rk(1, 2, _rkFromDouble(12345.0, scaled: true))),
        ],
      ));
      expect(rows, hasLength(2));
      expect(rows[1][0], '3.5');
      expect(rows[1][1], '42');
      expect(rows[1][2], '123.45');
    });

    test('非法字节抛出 FormatException', () {
      expect(() => XlsReader.readRows(<int>[1, 2, 3]),
          throwsA(isA<FormatException>()));
    });

    test('端到端：xls 转成题库 JSON 后可直接预览', () {
      final result = QuizExcelImporter.parse(
        _xlsWithRows(<List<String>>[
          <String>['题型', '题干', '选项A', '选项B', '', '答案', '解析'],
          <String>['单选题', '1 + 1 = ?', 'A. 1', 'B. 2', '', 'B', '基础加法'],
        ]),
        fileName: '测试题库.xls',
      );
      expect(result.bankName, '测试题库');
      expect(result.imported, 1);
      final bank = jsonDecode(result.json) as Map<String, dynamic>;
      final questions = bank['questions'] as List<dynamic>;
      expect((questions.first as Map<String, dynamic>)['type'],
          QuestionType.single.key);
      expect(
          (questions.first as Map<String, dynamic>)['answer'], <String>['B']);
    });
  });
}
