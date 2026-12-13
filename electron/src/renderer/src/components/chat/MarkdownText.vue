<script setup lang="ts">
import { computed } from 'vue'

const props = defineProps<{ text: string }>()

interface InlineSegment {
  text: string
  bold?: boolean
  code?: boolean
  italic?: boolean
}

type ParsedLine =
  | { kind: 'spacer' }
  | { kind: 'hr' }
  | { kind: 'line'; quote: boolean; bullet: boolean; segments: InlineSegment[] }

function inlineSpans(text: string): InlineSegment[] {
  const spans: InlineSegment[] = []
  const pattern = /(\*\*[^*]+\*\*|`[^`]+`|\*[^*]+\*)/g
  let cursor = 0
  for (const match of text.matchAll(pattern)) {
    const index = match.index ?? 0
    if (index > cursor) spans.push({ text: text.substring(cursor, index) })
    const token = match[0]
    if (token.startsWith('**') && token.endsWith('**')) {
      spans.push({ text: token.slice(2, -2), bold: true })
    } else if (token.startsWith('`') && token.endsWith('`')) {
      spans.push({ text: token.slice(1, -1), code: true })
    } else {
      spans.push({ text: token.slice(1, -1), italic: true })
    }
    cursor = index + token.length
  }
  if (cursor < text.length) spans.push({ text: text.substring(cursor) })
  if (spans.length === 0) spans.push({ text })
  return spans
}

const lines = computed<ParsedLine[]>(() => {
  const result: ParsedLine[] = []
  for (const raw of props.text.split('\n')) {
    const line = raw.replace(/\s+$/, '')
    if (line.trim().length === 0) {
      result.push({ kind: 'spacer' })
      continue
    }
    const trimmed = line.replace(/^\s+/, '')
    if (trimmed === '---' || trimmed === '***' || trimmed === '___') {
      result.push({ kind: 'hr' })
      continue
    }
    const quote = trimmed.startsWith('> ')
    const bullet = trimmed.startsWith('- ') || trimmed.startsWith('* ')
    const content = quote || bullet ? trimmed.substring(2) : trimmed
    result.push({
      kind: 'line',
      quote,
      bullet,
      segments: inlineSpans(content)
    })
  }
  return result
})
</script>

<template>
  <div class="markdown">
    <template v-for="(line, index) in lines" :key="index">
      <div v-if="line.kind === 'spacer'" class="spacer" />
      <hr v-else-if="line.kind === 'hr'" class="hr" />
      <div
        v-else
        class="line"
        :class="{ quote: line.quote, bullet: line.bullet }"
      >
        <span v-if="line.bullet" class="bullet">•&nbsp;&nbsp;</span>
        <span
          v-for="(segment, segmentIndex) in line.segments"
          :key="segmentIndex"
          :class="{
            bold: segment.bold,
            code: segment.code,
            italic: segment.italic
          }"
          >{{ segment.text }}</span
        >
      </div>
    </template>
  </div>
</template>

<style scoped>
.markdown {
  font-size: 16px;
  line-height: 1.7;
  letter-spacing: 0.1px;
  color: var(--text);
  user-select: text;
}

.spacer {
  height: 6px;
}

.hr {
  height: 1px;
  background: var(--hairline);
  margin: 8px 0;
}

.line {
  margin-bottom: 2px;
  white-space: pre-wrap;
  word-break: break-word;
}

.line.bullet {
  padding-left: 4px;
}

.line.quote {
  margin-left: 10px;
  padding-left: 10px;
  border-left: 2px solid var(--hairline-strong);
  color: var(--text-secondary);
  font-style: italic;
}

.bullet {
  color: var(--accent);
}

.bold {
  font-weight: 700;
}

.italic {
  font-style: italic;
}

.code {
  font-family: var(--font-mono);
  font-size: 14.5px;
  color: var(--text);
  background: var(--fill);
  border-radius: 5px;
  padding: 0 4px;
}
</style>
