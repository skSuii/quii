import 'dart:convert';
import 'dart:io';

/// 联网搜索失败（网络不可达、被限流、页面结构变化等）。
class WebSearchException implements Exception {
  const WebSearchException(this.message);

  final String message;

  @override
  String toString() => message;
}

/// 一条搜索结果。
class WebSearchResult {
  const WebSearchResult({
    required this.title,
    required this.url,
    required this.snippet,
  });

  final String title;
  final String url;
  final String snippet;
}

/// 联网搜索：请求 Bing 搜索结果页并提取标题 / 链接 / 摘要。
///
/// 只依赖 `dart:io`，不需要额外的搜索 API Key；在无法访问 Bing 的网络里
/// 会返回 [WebSearchException]，由对话层提示用户。
class WebSearchService {
  const WebSearchService();

  static const String _userAgent =
      'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 '
      '(KHTML, like Gecko) Chrome/124.0 Safari/537.36';

  Future<List<WebSearchResult>> search(
    String query, {
    int maxResults = 5,
  }) async {
    final trimmed = query.trim();
    if (trimmed.isEmpty) {
      throw const WebSearchException('搜索关键词不能为空');
    }
    final client = HttpClient()
      ..connectionTimeout = const Duration(seconds: 15);
    try {
      final uri = Uri.https('cn.bing.com', '/search', <String, String>{
        'q': trimmed,
      });
      final request = await client.getUrl(uri);
      request.headers.set(HttpHeaders.userAgentHeader, _userAgent);
      request.headers.set(
        HttpHeaders.acceptLanguageHeader,
        'zh-CN,zh;q=0.9,en;q=0.8',
      );
      final response =
          await request.close().timeout(const Duration(seconds: 20));
      if (response.statusCode != HttpStatus.ok) {
        throw WebSearchException('搜索服务返回 HTTP ${response.statusCode}');
      }
      final html = await response
          .transform(utf8.decoder)
          .join()
          .timeout(const Duration(seconds: 20));
      return parseBingResults(html, maxResults: maxResults);
    } on WebSearchException {
      rethrow;
    } on SocketException catch (error) {
      throw WebSearchException('无法连接搜索服务：${error.message}');
    } on HttpException catch (error) {
      throw WebSearchException('搜索请求失败：${error.message}');
    } finally {
      client.close(force: true);
    }
  }
}

/// 从 Bing 结果页 HTML 中提取结果（独立出来便于单元测试）。
List<WebSearchResult> parseBingResults(String html, {int maxResults = 5}) {
  final results = <WebSearchResult>[];
  final blocks = html.split('<li class="b_algo"');
  final titlePattern = RegExp(
    r'<h2[^>]*>\s*<a[^>]*href="([^"]+)"[^>]*>(.*?)</a>',
    dotAll: true,
  );
  final snippetPattern = RegExp(r'<p[^>]*>(.*?)</p>', dotAll: true);

  for (var index = 1; index < blocks.length; index++) {
    if (results.length >= maxResults) break;
    final block = blocks[index];
    final titleMatch = titlePattern.firstMatch(block);
    if (titleMatch == null) continue;
    final url = _decodeHtml(titleMatch.group(1) ?? '');
    final title = _stripTags(titleMatch.group(2) ?? '');
    if (url.isEmpty || title.isEmpty) continue;
    final snippetMatch = snippetPattern.firstMatch(block);
    results.add(
      WebSearchResult(
        title: title,
        url: url,
        snippet:
            snippetMatch == null ? '' : _stripTags(snippetMatch.group(1) ?? ''),
      ),
    );
  }
  return results;
}

String _stripTags(String html) => _decodeHtml(html.replaceAll(RegExp(r'<[^>]+>'), ' '))
    .replaceAll(RegExp(r'\s+'), ' ')
    .trim();

String _decodeHtml(String text) {
  var result = text
      .replaceAll('&amp;', '&')
      .replaceAll('&lt;', '<')
      .replaceAll('&gt;', '>')
      .replaceAll('&quot;', '"')
      .replaceAll('&#39;', "'")
      .replaceAll('&apos;', "'")
      .replaceAll('&nbsp;', ' ');
  result = result.replaceAllMapped(
    RegExp(r'&#(\d+);'),
    (match) => String.fromCharCode(int.parse(match.group(1)!)),
  );
  result = result.replaceAllMapped(
    RegExp(r'&#x([0-9a-fA-F]+);'),
    (match) => String.fromCharCode(int.parse(match.group(1)!, radix: 16)),
  );
  return result;
}
