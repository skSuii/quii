import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:quote/llm/llm_types.dart';
import 'package:quote/llm/local_files.dart';
import 'package:quote/llm/quote_tools.dart';
import 'package:quote/llm/web_search.dart';

/// 固定返回结果的联网搜索，避免测试依赖真实网络。
class _FakeWebSearch extends WebSearchService {
  const _FakeWebSearch();

  @override
  Future<List<WebSearchResult>> search(
    String query, {
    int maxResults = 5,
  }) async {
    return <WebSearchResult>[
      WebSearchResult(
        title: '示例结果',
        url: 'https://example.com/quote',
        snippet: '关于 $query 的摘要',
      ),
    ];
  }
}

void main() {
  group('QuoteToolExecutor 文件工具', () {
    late Directory tempDir;
    late QuoteToolExecutor executor;

    setUp(() async {
      tempDir = await Directory.systemTemp.createTemp('quote_llm_tools_');
      await Directory('${tempDir.path}${Platform.pathSeparator}sub').create();
      await File('${tempDir.path}${Platform.pathSeparator}notes.md')
          .writeAsString('第一行\n报价规则：按重量计算\n');
      await File(
        '${tempDir.path}${Platform.pathSeparator}sub${Platform.pathSeparator}quote.dart',
      ).writeAsString('void main() {}\n');
      executor = QuoteToolExecutor(
        fileTools: LocalFileTools(root: tempDir.path),
        webSearch: const _FakeWebSearch(),
      );
    });

    tearDown(() async {
      await tempDir.delete(recursive: true);
    });

    test('search_files 按文件名匹配并返回路径', () async {
      final outcome = await executor.execute(
        const LlmToolCall(
          id: 'c1',
          name: 'search_files',
          arguments: '{"query":"*.md"}',
        ),
      );

      expect(outcome.content, contains('notes.md'));
      expect(outcome.content, isNot(contains('quote.dart')));
    });

    test('read_file 读取正文并在越界路径上拒绝访问', () async {
      final outcome = await executor.execute(
        const LlmToolCall(
          id: 'c2',
          name: 'read_file',
          arguments: '{"path":"notes.md"}',
        ),
      );
      expect(outcome.content, contains('报价规则：按重量计算'));

      final blocked = await executor.execute(
        const LlmToolCall(
          id: 'c3',
          name: 'read_file',
          arguments: '{"path":"../outside.txt"}',
        ),
      );
      expect(blocked.content, contains('不在文件工作目录内'));
    });

    test('search_file_content 返回文件、行号与预览', () async {
      final outcome = await executor.execute(
        const LlmToolCall(
          id: 'c4',
          name: 'search_file_content',
          arguments: '{"query":"报价","file_extension":"md"}',
        ),
      );

      expect(outcome.content, contains('notes.md:2'));
      expect(outcome.content, contains('报价规则'));
    });

    test('未知工具返回提示而不是抛错', () async {
      final outcome = await executor.execute(
        const LlmToolCall(id: 'c5', name: 'unknown_tool', arguments: '{}'),
      );
      expect(outcome.content, contains('未知工具'));
    });
  });

  group('QuoteToolExecutor 联网搜索', () {
    test('web_search 格式化标题、链接与摘要', () async {
      final executor = QuoteToolExecutor(
        fileTools: LocalFileTools(root: Directory.systemTemp.path),
        webSearch: const _FakeWebSearch(),
      );

      final outcome = await executor.execute(
        const LlmToolCall(
          id: 'w1',
          name: 'web_search',
          arguments: '{"query":"铝板价格","max_results":3}',
        ),
      );

      expect(outcome.content, contains('示例结果'));
      expect(outcome.content, contains('https://example.com/quote'));
      expect(outcome.content, contains('铝板价格'));
    });
  });

  group('parseBingResults', () {
    test('从结果页 HTML 提取标题、链接与摘要', () {
      const html = '''
<li class="b_algo"><h2><a href="https://example.com/a">结果一</a></h2>
<p>摘要一</p></li>
<li class="b_algo"><h2><a href="https://example.com/b">结果二</a></h2>
<p>摘要二</p></li>
''';

      final results = parseBingResults(html, maxResults: 5);

      expect(results, hasLength(2));
      expect(results.first.title, '结果一');
      expect(results.first.url, 'https://example.com/a');
      expect(results.first.snippet, '摘要一');
    });

    test('遵守 maxResults 上限', () {
      const html = '''
<li class="b_algo"><h2><a href="https://example.com/a">结果一</a></h2></li>
<li class="b_algo"><h2><a href="https://example.com/b">结果二</a></h2></li>
''';

      expect(parseBingResults(html, maxResults: 1), hasLength(1));
    });
  });
}
