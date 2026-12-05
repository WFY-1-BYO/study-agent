/// T-103 · 深链模型、校验、序列化。
///
/// 只依赖 core.dart / 标准库；不 import dart:io。
library study_agent.app_links;

import 'dart:convert';

import 'core.dart';

/// AppLink：字段顺序固定为 id / label / uri / fallbackUrl / builtin。
class AppLink {
  final String id;
  final String label;
  final String uri;
  final String fallbackUrl;
  final bool builtin;

  AppLink({
    required this.id,
    required this.label,
    required this.uri,
    required this.fallbackUrl,
    required this.builtin,
  }) {
    if (id.isEmpty || id.length > 2048) {
      throw const ValidationError('AppLink.id 非法');
    }
    validateLinkInput(label: label, uri: uri, fallbackUrl: fallbackUrl);
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'label': label,
        'uri': uri,
        'fallbackUrl': fallbackUrl,
        'builtin': builtin,
      };

  static AppLink fromJson(Object? json) {
    if (json is! Map) {
      throw const ValidationError('AppLink 应为对象');
    }

    final m = Map<String, dynamic>.from(json);
    final id = _requireString(m, 'id', 'AppLink');
    final label = _requireString(m, 'label', 'AppLink');
    final uri = _requireString(m, 'uri', 'AppLink');
    final fallbackUrl = _requireString(m, 'fallbackUrl', 'AppLink');
    final builtin = m['builtin'];

    if (builtin is! bool) {
      throw const ValidationError('AppLink.builtin 应为布尔');
    }

    return AppLink(
      id: id,
      label: label,
      uri: uri,
      fallbackUrl: fallbackUrl,
      builtin: builtin,
    );
  }
}

String _requireString(Map<String, dynamic> m, String key, String where) {
  final v = m[key];
  if (v is! String) {
    throw ValidationError('$where.$key 应为字符串');
  }
  return v;
}

/// 内置三项，值照 deeplinks.md。
final List<AppLink> builtinAppLinks = List<AppLink>.unmodifiable(<AppLink>[
  AppLink(
    id: 'bilibili',
    label: 'B 站',
    uri: 'bilibili://',
    fallbackUrl: 'https://www.bilibili.com',
    builtin: true,
  ),
  AppLink(
    id: 'workbuddy',
    label: 'WorkBuddy',
    uri: '',
    fallbackUrl: '',
    builtin: true,
  ),
  AppLink(
    id: 'maimemo',
    label: '不背单词',
    uri: '',
    fallbackUrl: '',
    builtin: true,
  ),
]);

final RegExp _customScheme = RegExp(r'^[A-Za-z][A-Za-z0-9+.\-]*://');

/// 是否允许的 URI。
bool isAllowedUri(String value) {
  final lower = value.toLowerCase();

  if (lower.startsWith('intent:') ||
      lower.startsWith('file:') ||
      lower.startsWith('javascript:')) {
    return false;
  }

  if (lower.startsWith('http://') || lower.startsWith('https://')) {
    return true;
  }

  return _customScheme.hasMatch(value);
}

void _validateUriValue(String value, String field) {
  if (value.length > 2048) {
    throw ValidationError('$field 长度超过 2048');
  }
  if (value.isEmpty) {
    return;
  }
  if (!isAllowedUri(value)) {
    throw ValidationError('$field 非法 URI');
  }
}

/// 校验 add 输入 / AppLink 字段。
void validateLinkInput({
  required String label,
  required String uri,
  required String fallbackUrl,
}) {
  final trimmed = label.trim();
  if (trimmed.isEmpty) {
    throw const ValidationError('label 不能为空');
  }
  if (label.length > 2048 ||
      uri.length > 2048 ||
      fallbackUrl.length > 2048) {
    throw const ValidationError('字段长度超过 2048');
  }

  _validateUriValue(uri, 'uri');
  _validateUriValue(fallbackUrl, 'fallbackUrl');
}

/// remove 结果，对应原生 { ok, error }。
class AppLinkRemoveResult {
  final bool ok;
  final String? error;

  const AppLinkRemoveResult({required this.ok, this.error});

  Map<String, dynamic> toJson() => {
        'ok': ok,
        if (error != null) 'error': error,
      };
}

/// 纯 Dart 内存版 AppLinkStore，供测试与页面层复用。
class AppLinkStore {
  final List<AppLink> _items = <AppLink>[];
  int _seq;

  AppLinkStore({
    List<AppLink>? items,
    bool includeBuiltins = true,
    int startSeq = 1,
  }) : _seq = startSeq {
    if (items != null) {
      _items.addAll(items);
    } else if (includeBuiltins) {
      _items.addAll(builtinAppLinks);
    }
  }

  List<AppLink> list() => List<AppLink>.unmodifiable(_items);

  AppLink? findById(String id) {
    for (final item in _items) {
      if (item.id == id) {
        return item;
      }
    }
    return null;
  }

  AppLink add({
    required String label,
    String uri = '',
    String fallbackUrl = '',
  }) {
    final normalizedLabel = label.trim();
    validateLinkInput(
      label: normalizedLabel,
      uri: uri,
      fallbackUrl: fallbackUrl,
    );

    final id = _nextId();
    final link = AppLink(
      id: id,
      label: normalizedLabel,
      uri: uri,
      fallbackUrl: fallbackUrl,
      builtin: false,
    );
    _items.add(link);
    return link;
  }

  AppLinkRemoveResult remove(String id) {
    final index = _items.indexWhere((e) => e.id == id);
    if (index < 0) {
      return const AppLinkRemoveResult(ok: false, error: 'NOT_FOUND');
    }
    if (_items[index].builtin) {
      return const AppLinkRemoveResult(ok: false, error: 'BLOCKED');
    }
    _items.removeAt(index);
    return const AppLinkRemoveResult(ok: true);
  }

  String toJsonString() => serializeAppLinks(_items);

  String _nextId() {
    while (true) {
      final id = makeId('custom', _seq++);
      if (builtinAppLinks.any((e) => e.id == id)) {
        continue;
      }
      if (_items.any((e) => e.id == id)) {
        continue;
      }
      return id;
    }
  }
}

String serializeAppLinks(List<AppLink> links) {
  return jsonEncode(links.map((e) => e.toJson()).toList());
}

List<AppLink> parseAppLinks(String raw) {
  final decoded = jsonDecode(raw);
  if (decoded is! List) {
    throw const ValidationError('app_links 应为数组');
  }
  return decoded.map<AppLink>((e) => AppLink.fromJson(e)).toList();
}
