import 'dart:io';

/// 粗略统计 lib 下出现的中文字符串字面量，排除整行注释。
void main() {
  final List<FileSystemEntity> entities = Directory('lib').listSync(recursive: true);
  final Map<String, int> counts = <String, int>{};
  final Set<String> unique = <String>{};
  for (final FileSystemEntity entity in entities) {
    if (entity is! File || !entity.path.endsWith('.dart')) continue;
    final String source = File(entity.path).readAsStringSync();
    final RegExp re = RegExp(r'''(['"])((?:\\.|(?!\1).)*)\1''');
    for (final RegExpMatch m in re.allMatches(source)) {
      final String value = m.group(2) ?? '';
      if (!RegExp(r'[\u4e00-\u9fff]').hasMatch(value)) continue;
      final int lineStart = source.lastIndexOf('\n', m.start) + 1;
      final String line = source.substring(lineStart, m.start);
      if (line.trimLeft().startsWith('//')) continue;
      unique.add(value);
      counts[entity.path] = (counts[entity.path] ?? 0) + 1;
    }
  }
  final List<MapEntry<String, int>> sorted = counts.entries.toList()
    ..sort((a, b) => b.value.compareTo(a.value));
  for (final MapEntry<String, int> e in sorted) {
    stdout.writeln('${e.value}\t${e.key}');
  }
  stdout.writeln('TOTAL files=${sorted.length} unique=$unique');
}
