import 'dart:typed_data';

/// 读取旧版 Excel（97-2003，BIFF8 / OLE2 复合文档）的工作表为行列表。
///
/// 只读取第一个可见 worksheet，零外部依赖。输出格式与 xlsx 读取器一致：
/// 每个单元格转成字符串，行内保留空列（题库导入依赖空列分隔选项与答案）。
class XlsReader {
  XlsReader._();

  /// OLE2 复合文档签名：D0 CF 11 E0 A1 B1 1A E1。
  static const List<int> ole2Signature = <int>[
    0xD0,
    0xCF,
    0x11,
    0xE0,
    0xA1,
    0xB1,
    0x1A,
    0xE1,
  ];

  static bool looksLikeXls(List<int> bytes) {
    if (bytes.length < 8) return false;
    for (var i = 0; i < ole2Signature.length; i++) {
      if (bytes[i] != ole2Signature[i]) return false;
    }
    return true;
  }

  static List<List<String>> readRows(List<int> bytes) {
    final data = bytes is Uint8List ? bytes : Uint8List.fromList(bytes);
    final cf = _CompoundFile(data);
    final workbook = cf.stream('Workbook') ?? cf.stream('Book');
    if (workbook == null) {
      throw const FormatException('OLE2 中没有 Workbook 流');
    }
    return _BiffWorkbook(workbook).readRows();
  }
}

class _CompoundFile {
  _CompoundFile(this._data) : _view = ByteData.sublistView(_data) {
    if (_data.length < 512 || !XlsReader.looksLikeXls(_data)) {
      throw const FormatException('不是 OLE2 复合文档');
    }
    _sectorSize = 1 << _u16(30);
    _miniSectorSize = 1 << _u16(32);
    if (_sectorSize < 512 || _sectorSize > 4096) {
      throw const FormatException('不支持的扇区大小');
    }
    _readFat();
    _readDirectory();
    _readMiniStream();
  }

  final Uint8List _data;
  final ByteData _view;
  late final int _sectorSize;
  late final int _miniSectorSize;
  late final List<int> _fat;
  late final List<int> _miniFat;
  late final List<_DirectoryEntry> _entries;
  Uint8List _miniStream = Uint8List(0);

  int _u16(int offset) => _view.getUint16(offset, Endian.little);
  int _u32(int offset) => _view.getUint32(offset, Endian.little);

  Uint8List _sector(int index) {
    final start = (index + 1) * _sectorSize;
    if (start < 0 || start + _sectorSize > _data.length) {
      return Uint8List(0);
    }
    return _data.sublist(start, start + _sectorSize);
  }

  List<int> _u32List(Uint8List bytes) {
    final view = ByteData.sublistView(bytes);
    final count = bytes.length ~/ 4;
    return List<int>.generate(
        count, (i) => view.getUint32(i * 4, Endian.little),
        growable: false);
  }

  void _readFat() {
    final fatSectorCount = _u32(44);
    if (fatSectorCount == 0 || fatSectorCount > 0x100000) {
      throw const FormatException('FAT 扇区数量异常');
    }
    final fatSectors = <int>[];
    for (var i = 0; i < 109; i++) {
      final sector = _u32(76 + i * 4);
      if (sector < 0xFFFFFFF0) fatSectors.add(sector);
      if (fatSectors.length >= fatSectorCount) break;
    }
    var difat = _u32(68);
    var guard = 0;
    while (fatSectors.length < fatSectorCount &&
        difat < 0xFFFFFFF0 &&
        guard++ < 0x10000) {
      final values = _u32List(_sector(difat));
      if (values.isEmpty) break;
      for (var i = 0;
          i < values.length - 1 && fatSectors.length < fatSectorCount;
          i++) {
        if (values[i] < 0xFFFFFFF0) fatSectors.add(values[i]);
      }
      difat = values.last;
    }
    if (fatSectors.length < fatSectorCount) {
      throw const FormatException('FAT 链不完整');
    }
    _fat = <int>[];
    for (final sector in fatSectors.take(fatSectorCount)) {
      _fat.addAll(_u32List(_sector(sector)));
    }

    final miniFatSectors = _chain(_u32(60), _fat);
    _miniFat = <int>[];
    for (final sector in miniFatSectors) {
      _miniFat.addAll(_u32List(_sector(sector)));
    }
  }

  List<int> _chain(int start, List<int> table) {
    final out = <int>[];
    final seen = <int>{};
    var sector = start;
    while (sector < 0xFFFFFFF0 &&
        !seen.contains(sector) &&
        sector < table.length) {
      out.add(sector);
      seen.add(sector);
      sector = table[sector];
    }
    return out;
  }

  Uint8List _readStreamed(
      int start, int size, List<int> table, int unitSize, Uint8List source) {
    final out = BytesBuilder(copy: true);
    final seen = <int>{};
    var sector = start;
    while (sector < 0xFFFFFFF0 &&
        !seen.contains(sector) &&
        sector < table.length &&
        out.length < size) {
      seen.add(sector);
      // 主 FAT 扇区在文件里的偏移是 (sector + 1) × sectorSize（前面有 512 字节
      // 头）；mini stream 是独立编址，直接从 0 开始。
      final offset =
          unitSize == _sectorSize ? (sector + 1) * unitSize : sector * unitSize;
      if (offset >= 0 && offset + unitSize <= source.length) {
        out.add(source.sublist(offset, offset + unitSize));
      } else if (unitSize == _sectorSize) {
        final bytes = _sector(sector);
        if (bytes.isNotEmpty) out.add(bytes);
      }
      sector = table[sector];
    }
    final bytes = out.takeBytes();
    return bytes.length > size ? bytes.sublist(0, size) : bytes;
  }

  void _readDirectory() {
    final bytes = _readStreamed(_u32(48), 0x7FFFFFFF, _fat, _sectorSize, _data);
    _entries = <_DirectoryEntry>[];
    for (var offset = 0; offset + 128 <= bytes.length; offset += 128) {
      final entry = bytes.sublist(offset, offset + 128);
      final view = ByteData.sublistView(entry);
      final nameLength = view.getUint16(64, Endian.little);
      final units = nameLength >= 2 ? (nameLength - 2) ~/ 2 : 0;
      final name = String.fromCharCodes(
        List<int>.generate(units, (i) => view.getUint16(i * 2, Endian.little)),
      );
      final size = view.getUint32(120, Endian.little) |
          (view.getUint32(124, Endian.little) << 32);
      _entries.add(_DirectoryEntry(
        name: name,
        type: entry[66],
        startSector: view.getUint32(116, Endian.little),
        size: size,
      ));
    }
  }

  void _readMiniStream() {
    final root = _entries.where((e) => e.type == 5).firstOrNull;
    if (root == null || root.size == 0) return;
    _miniStream =
        _readStreamed(root.startSector, root.size, _fat, _sectorSize, _data);
  }

  Uint8List? stream(String name) {
    for (final entry in _entries) {
      if (entry.type != 2 || entry.name.toLowerCase() != name.toLowerCase()) {
        continue;
      }
      if (entry.size >= 4096 || _miniStream.isEmpty) {
        return _readStreamed(
            entry.startSector, entry.size, _fat, _sectorSize, _data);
      }
      return _readStreamed(entry.startSector, entry.size, _miniFat,
          _miniSectorSize, _miniStream);
    }
    return null;
  }
}

class _DirectoryEntry {
  const _DirectoryEntry({
    required this.name,
    required this.type,
    required this.startSector,
    required this.size,
  });

  final String name;
  final int type;
  final int startSector;
  final int size;
}

class _BiffRecord {
  const _BiffRecord(this.id, this.data);

  final int id;
  final Uint8List data;
}

class _BiffWorkbook {
  _BiffWorkbook(this._bytes) : _view = ByteData.sublistView(_bytes);

  final Uint8List _bytes;
  final ByteData _view;
  final List<String> _sharedStrings = <String>[];
  final Map<int, Map<int, String>> _cells = <int, Map<int, String>>{};

  int _u16(int offset, {ByteData? view}) {
    final target = view ?? _view;
    if (offset + 2 > target.lengthInBytes) return 0;
    return target.getUint16(offset, Endian.little);
  }

  List<_BiffRecord> _records() {
    final records = <_BiffRecord>[];
    var offset = 0;
    while (offset + 4 <= _bytes.length) {
      final id = _view.getUint16(offset, Endian.little);
      final length = _view.getUint16(offset + 2, Endian.little);
      final start = offset + 4;
      if (start + length > _bytes.length) break;
      records.add(_BiffRecord(id, _bytes.sublist(start, start + length)));
      offset = start + length;
    }
    return records;
  }

  List<List<String>> readRows() {
    final records = _records();
    var inSheet = false;
    var sheetSeen = false;
    for (var i = 0; i < records.length; i++) {
      final record = records[i];
      switch (record.id) {
        case 0x0809: // BOF
          final kind = _u16(2, view: ByteData.sublistView(record.data));
          if (kind == 0x0010) {
            if (sheetSeen) return _buildRows();
            sheetSeen = true;
            inSheet = true;
          } else {
            inSheet = false;
          }
        case 0x000A: // EOF
          if (inSheet) return _buildRows();
        case 0x00FC: // SST
          final segments = <Uint8List>[record.data];
          var j = i;
          while (j + 1 < records.length && records[j + 1].id == 0x003C) {
            segments.add(records[j + 1].data);
            j++;
          }
          _readSharedStrings(segments);
          i = j;
        case 0x00FD: // LABELSST
          _readLabelSst(record.data);
        case 0x0204: // LABEL
          _readLabel(record.data);
        case 0x0203: // NUMBER
          _readNumber(record.data);
        case 0x027E: // RK
          _readRk(record.data);
        case 0x00BD: // MULRK
          _readMulRk(record.data);
        case 0x0006: // FORMULA（读缓存结果）
          _readFormula(record.data);
        case 0x0205: // BOOLERR
          _readBoolErr(record.data);
      }
    }
    return _buildRows();
  }

  void _readSharedStrings(List<Uint8List> segments) {
    final reader = _Segments(segments);
    reader.u32(); // cstTotal
    final count = reader.u32(); // cstUnique
    if (count <= 0 || count > 1000000) return;
    for (var i = 0; i < count && !reader.done; i++) {
      _sharedStrings.add(reader.string());
    }
  }

  void _putCell(int row, int col, String value) {
    (_cells[row] ??= <int, String>{})[col] = value;
  }

  void _readLabelSst(Uint8List data) {
    if (data.length < 10) return;
    final view = ByteData.sublistView(data);
    final index = view.getUint32(6, Endian.little);
    if (index < 0 || index >= _sharedStrings.length) return;
    _putCell(view.getUint16(0, Endian.little), view.getUint16(2, Endian.little),
        _sharedStrings[index]);
  }

  void _readLabel(Uint8List data) {
    if (data.length < 9) return;
    final view = ByteData.sublistView(data);
    final row = view.getUint16(0, Endian.little);
    final col = view.getUint16(2, Endian.little);
    final cch = view.getUint16(6, Endian.little);
    final flags = data[8];
    final reader = _Segments(<Uint8List>[data.sublist(9)]);
    _putCell(row, col, reader.chars(cch, flags));
  }

  void _readNumber(Uint8List data) {
    if (data.length < 14) return;
    final view = ByteData.sublistView(data);
    final value = view.getFloat64(6, Endian.little);
    _putCell(view.getUint16(0, Endian.little), view.getUint16(2, Endian.little),
        _numberText(value));
  }

  void _readRk(Uint8List data) {
    if (data.length < 10) return;
    final view = ByteData.sublistView(data);
    _putCell(view.getUint16(0, Endian.little), view.getUint16(2, Endian.little),
        _rkText(view.getUint32(6, Endian.little)));
  }

  void _readMulRk(Uint8List data) {
    if (data.length < 10) return;
    final view = ByteData.sublistView(data);
    final row = view.getUint16(0, Endian.little);
    final firstCol = view.getUint16(2, Endian.little);
    final count = (data.length - 6) ~/ 6;
    for (var i = 0; i < count; i++) {
      final offset = 4 + i * 6;
      _putCell(row, firstCol + i,
          _rkText(view.getUint32(offset + 2, Endian.little)));
    }
  }

  void _readFormula(Uint8List data) {
    if (data.length < 15) return;
    final view = ByteData.sublistView(data);
    final row = view.getUint16(0, Endian.little);
    final col = view.getUint16(2, Endian.little);
    final resultType = data[6];
    if (resultType == 0) {
      _putCell(row, col, _numberText(view.getFloat64(6, Endian.little)));
    } else if (resultType == 1 && data.length >= 11) {
      final cch = view.getUint16(8, Endian.little);
      final reader = _Segments(<Uint8List>[data.sublist(11)]);
      _putCell(row, col, reader.chars(cch, 0));
    } else if (resultType == 2) {
      _putCell(row, col, data[8] == 1 ? 'true' : 'false');
    }
  }

  void _readBoolErr(Uint8List data) {
    if (data.length < 8) return;
    final view = ByteData.sublistView(data);
    _putCell(view.getUint16(0, Endian.little), view.getUint16(2, Endian.little),
        data[7] == 0 ? (data[6] == 1 ? 'true' : 'false') : '#ERROR!');
  }

  static String _rkText(int rk) {
    final isInteger = (rk & 0x02) != 0;
    final scaled = (rk & 0x01) != 0;
    num value;
    if (isInteger) {
      value = rk >> 2;
    } else {
      // RK 的高 30 位存的是 IEEE754 double 的高 30 位，低 34 位补零。
      final buffer = ByteData(8)
        ..setUint32(0, 0, Endian.little)
        ..setUint32(4, rk & 0xFFFFFFFC, Endian.little);
      value = buffer.getFloat64(0, Endian.little);
    }
    if (scaled) value = value / 100;
    return _numberText(value);
  }

  static String _numberText(num value) {
    if (value is int) return value.toString();
    if (value.isNaN || value.isInfinite) return '';
    if (value == value.roundToDouble()) return value.toInt().toString();
    return value.toString();
  }

  List<List<String>> _buildRows() {
    final result = <List<String>>[];
    final rowIndexes = _cells.keys.toList()..sort();
    for (final rowIndex in rowIndexes) {
      final columns = _cells[rowIndex]!;
      var width = 0;
      for (final col in columns.keys) {
        if (col + 1 > width) width = col + 1;
      }
      final row = List<String>.filled(width, '');
      columns.forEach((col, value) => row[col] = value);
      while (row.isNotEmpty && row.last.isEmpty) {
        row.removeLast();
      }
      if (row.any((value) => value.trim().isNotEmpty)) {
        result.add(row);
      }
    }
    return result;
  }
}

/// 跨 Continue 记录读取 BIFF8 字符串流。
class _Segments {
  _Segments(this._segments);

  final List<Uint8List> _segments;
  var _index = 0;
  var _offset = 0;

  bool get done => _index >= _segments.length;

  int _byte() {
    while (_index < _segments.length && _offset >= _segments[_index].length) {
      _index++;
      _offset = 0;
    }
    if (_index >= _segments.length) return 0;
    return _segments[_index][_offset++];
  }

  int u16() => _byte() | (_byte() << 8);

  int u32() => u16() | (u16() << 16);

  /// 读 `count` 个字符。跨段时下一段首字节是重复的标志位，需跳过。
  String chars(int count, int flags) {
    final highByte = (flags & 0x01) != 0;
    final rich = (flags & 0x08) != 0;
    final extended = (flags & 0x04) != 0;
    final buffer = StringBuffer();
    var segment = _index;
    for (var i = 0; i < count && !done; i++) {
      if (_index != segment) {
        _byte(); // 续段的字符标志位
        segment = _index;
      }
      final first = _byte();
      final code = highByte ? first | (_byte() << 8) : first;
      buffer.writeCharCode(code);
    }
    if (rich) {
      final runs = u16();
      for (var i = 0; i < runs * 4 && !done; i++) {
        _byte();
      }
    }
    if (extended) {
      final size = u32();
      for (var i = 0; i < size && !done; i++) {
        _byte();
      }
    }
    return buffer.toString();
  }

  /// SST 条目：2 字节字符数 + 1 字节标志位 + 字符数据。
  String string() {
    final count = u16();
    if (count == 0) return '';
    return chars(count, _byte());
  }
}
