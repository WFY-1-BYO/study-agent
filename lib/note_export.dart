/// T-105 · 笔记导出载荷生成与校验。只依赖 core.dart / models.dart。
library study_agent.note_export;

import 'core.dart';
import 'models.dart';

final RegExp _allowedChar = RegExp(r'[A-Za-z0-9._-]');

/// 从 NoteDocument 生成导出载荷。
/// 可选 [now] 用于测试注入时间；默认 DateTime.now()。必填签名不变。
Map<String, dynamic> buildExportPayload(
  NoteDocument n, {
  required String format,
  DateTime? now,
}) {
  if (format != 'pdf' && format != 'md') {
    throw ValidationError('format 非法: $format');
  }

  final parts = <String>[];
  for (final block in n.blocks) {
    final trimmed = block.trim();
    if (trimmed.isNotEmpty) parts.add(trimmed);
  }
  final text = parts.join('\n\n');
  if (text.isEmpty) {
    throw const ValidationError('笔记内容为空，不能导出');
  }

  String title = '未命名笔记';
  for (final block in n.blocks) {
    final trimmed = block.trim();
    if (trimmed.isNotEmpty) {
      title = trimmed.length > 30 ? trimmed.substring(0, 30) : trimmed;
      break;
    }
  }

  final epoch = (now ?? DateTime.now()).millisecondsSinceEpoch ~/ 1000;
  final cleaned = cleanFileName(title);
  final fileName = 'note-$cleaned-$epoch.$format';

  return <String, dynamic>{
    'noteId': n.id,
    'title': title,
    'format': format,
    'text': text,
    'fileName': fileName,
  };
}

/// 文件名清洗：只留 [A-Za-z0-9._-]，其余→_，连续_合并，连续.→_，
/// 去首尾 ._-，截到 40，空则 note。
String cleanFileName(String title) {
  final buf = StringBuffer();
  for (final rune in title.runes) {
    final ch = String.fromCharCode(rune);
    if (_allowedChar.hasMatch(ch)) {
      buf.write(ch);
    } else {
      buf.write('_');
    }
  }
  var s = buf.toString();
  s = s.replaceAll(RegExp(r'_+'), '_');
  s = s.replaceAll(RegExp(r'\.{2,}'), '_');
  s = s.replaceAll(RegExp(r'_+'), '_');
  s = s.replaceAll(RegExp(r'^[._-]+'), '');
  s = s.replaceAll(RegExp(r'[._-]+$'), '');
  if (s.length > 40) s = s.substring(0, 40);
  s = s.replaceAll(RegExp(r'^[._-]+'), '');
  s = s.replaceAll(RegExp(r'[._-]+$'), '');
  if (s.isEmpty) s = 'note';
  return s;
}
