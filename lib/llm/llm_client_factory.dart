import 'package:quote/llm/anthropic_client.dart';
import 'package:quote/llm/gemini_client.dart';
import 'package:quote/llm/llm_client.dart';
import 'package:quote/llm/llm_types.dart';
import 'package:quote/llm/openai_client.dart';

/// 按配置选择协议客户端。
///
/// 默认走 OpenAI 兼容协议；Claude 走 Anthropic Messages，
/// Gemini 走 Google generateContent。
LlmClient createLlmClient(LlmConfig config) {
  return switch (config.protocol) {
    LlmApiProtocol.openAiCompatible => const OpenAiCompatibleClient(),
    LlmApiProtocol.anthropic => const AnthropicClient(),
    LlmApiProtocol.gemini => const GeminiClient(),
  };
}
