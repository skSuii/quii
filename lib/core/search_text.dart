/// 检索文本归一化与中文切分。
///
/// FTS5 的 `unicode61` 会把一整段连续汉字当成一个 token，直接用整段查询
/// 命中率很低。这里把汉字串展开成 bigram 写入索引，查询时也用 bigram
/// 组合成 AND 表达式，从而近似「包含」语义。
library;

bool _isCjk(int rune) =>
    (rune >= 0x4E00 && rune <= 0x9FFF) ||
    (rune >= 0x3400 && rune <= 0x4DBF) ||
    (rune >= 0xF900 && rune <= 0xFAFF);

/// 全角转半角、英文小写、压缩空白。
String normalizeSearchText(String input) {
  final buffer = StringBuffer();
  for (final rune in input.runes) {
    var value = rune;
    if (value == 0x3000) {
      value = 0x20;
    } else if (value >= 0xFF01 && value <= 0xFF5E) {
      value -= 0xFEE0;
    }
    if (value >= 0x41 && value <= 0x5A) value += 0x20;
    buffer.writeCharCode(value);
  }
  return buffer
      .toString()
      .replaceAll(RegExp(r'\s+'), ' ')
      .trim();
}

/// 写入 FTS 的文本：原文 + 每个汉字连续段的 bigram。
String expandForIndex(String input) {
  final normalized = normalizeSearchText(input);
  if (normalized.isEmpty) return '';

  final extra = <String>[];
  final run = StringBuffer();
  void flush() {
    final text = run.toString();
    if (text.length > 1) {
      for (var i = 0; i + 1 < text.length; i++) {
        extra.add(text.substring(i, i + 2));
      }
    }
    run.clear();
  }

  for (final rune in normalized.runes) {
    if (_isCjk(rune)) {
      run.writeCharCode(rune);
    } else {
      flush();
    }
  }
  flush();

  return extra.isEmpty ? normalized : '$normalized ${extra.join(' ')}';
}

/// 从文本中抽出数字（含小数），用于 `normalized_numbers` 列。
String extractNumbers(String input) {
  final matches = RegExp(
    r'[0-9]+(?:\.[0-9]+)?',
  ).allMatches(normalizeSearchText(input));
  final unique = <String>{};
  for (final match in matches) {
    unique.add(match.group(0)!);
  }
  return unique.join(' ');
}

String _quoteTerm(String term) {
  if (term.endsWith('*')) {
    // 单字前缀匹配：汉字是合法 bareword，直接 `铝*`。
    return term;
  }
  return '"$term"';
}

/// 把用户输入转成 FTS5 查询表达式；没有可用词时返回空串。
String buildFtsQuery(String input) {
  final normalized = normalizeSearchText(input);
  if (normalized.isEmpty) return '';

  final terms = <String>[];
  final seen = <String>{};
  void add(String term) {
    if (term.isEmpty || !seen.add(term)) return;
    terms.add(term);
  }

  final cjk = StringBuffer();
  final ascii = StringBuffer();

  void flushCjk() {
    final text = cjk.toString();
    if (text.isEmpty) return;
    if (text.length == 1) {
      add('$text*');
    } else {
      for (var i = 0; i + 1 < text.length; i++) {
        add(text.substring(i, i + 2));
      }
    }
    cjk.clear();
  }

  void flushAscii() {
    final text = ascii.toString();
    if (text.isEmpty) return;
    for (final token in text.split(RegExp(r'[^a-z0-9]+'))) {
      add(token);
    }
    ascii.clear();
  }

  for (final rune in normalized.runes) {
    if (_isCjk(rune)) {
      flushAscii();
      cjk.writeCharCode(rune);
    } else if ((rune >= 0x61 && rune <= 0x7A) ||
        (rune >= 0x30 && rune <= 0x39)) {
      flushCjk();
      ascii.writeCharCode(rune);
    } else {
      flushCjk();
      flushAscii();
    }
  }
  flushCjk();
  flushAscii();

  return terms.map(_quoteTerm).join(' AND ');
}
