// @vitest-environment jsdom
import { flushPromises, mount } from '@vue/test-utils'
import { beforeEach, describe, expect, test } from 'vitest'
import { nextTick } from 'vue'
import type { ChatConversation } from '@shared/chat'
import ChatSidebar from '@renderer/components/chat/ChatSidebar.vue'
import MarkdownText from '@renderer/components/chat/MarkdownText.vue'
import ReasoningBlock from '@renderer/components/chat/ReasoningBlock.vue'
import RunDetailsPanel from '@renderer/components/chat/RunDetailsPanel.vue'
import ToolCallTile from '@renderer/components/chat/ToolCallTile.vue'
import { ChatHistoryManager } from '@renderer/managers/chatHistory'
import {
  cacheHitRate,
  formatTokenRate,
  tokensPerSecond
} from '@renderer/utils/format'
import { installBridge } from './helpers/bridge'

beforeEach(() => {
  installBridge()
})

describe('ChatSidebar', () => {
  test('侧边栏展示会话列表并响应新建 / 选择', async () => {
    const history = ChatHistoryManager.instance
    await history.init()
    history.newConversation()

    let newCount = 0
    let selected: ChatConversation | null = null
    const wrapper = mount(ChatSidebar, {
      props: {
        activeId: history.activeId.value,
        onNew: () => newCount++,
        onSelect: (conversation: ChatConversation) => {
          selected = conversation
        },
        onDelete: () => undefined
      }
    })
    await nextTick()

    expect(wrapper.find('button[title="新建会话"]').exists()).toBe(true)
    expect(wrapper.find('input').exists()).toBe(true)

    await wrapper.find('button[title="新建会话"]').trigger('click')
    expect(newCount).toBe(1)

    const tile = wrapper.find('.conversation')
    expect(tile.exists()).toBe(true)
    await tile.trigger('click')
    expect(selected).not.toBeNull()
  })

  test('侧边栏可以收起为窄栏并重新展开', async () => {
    const history = ChatHistoryManager.instance
    await history.init()

    const wrapper = mount(ChatSidebar, {
      props: {
        activeId: history.activeId.value,
        collapsed: false,
        onSelect: () => undefined,
        onNew: () => undefined,
        onDelete: () => undefined
      }
    })
    await nextTick()

    expect(wrapper.find('input').exists()).toBe(true)
    await wrapper.find('button[title="收起侧边栏"]').trigger('click')
    expect(wrapper.emitted('toggle-collapsed')).toHaveLength(1)

    await wrapper.setProps({ collapsed: true })
    expect(wrapper.find('input').exists()).toBe(false)
    // 收起后侧边栏不显示任何图标；展开入口在页面右上角。
    expect(wrapper.find('button').exists()).toBe(false)
  })
})

describe('对话渲染', () => {
  test('思考过程可折叠，展开后显示内容', async () => {
    const wrapper = mount(ReasoningBlock, {
      props: { text: '先确认规格与数量' }
    })
    expect(wrapper.text()).toContain('思考过程')

    const collapsible = wrapper.find('.collapsible')
    expect(collapsible.classes()).not.toContain('open')

    await wrapper.find('.header').trigger('click')
    expect(wrapper.find('.collapsible').classes()).toContain('open')
    expect(wrapper.find('.body').text()).toContain('先确认规格与数量')

    await wrapper.find('.header').trigger('click')
    expect(wrapper.find('.collapsible').classes()).not.toContain('open')
  })

  test('Markdown 内容渲染加粗与列表，不显示原始标记', () => {
    const text =
      '**4. 外部信息查询**\n- 联网搜索最新行情、产品参数、价格参考，并注明来源'
    const wrapper = mount(MarkdownText, { props: { text } })

    expect(wrapper.text()).toContain('4. 外部信息查询')
    expect(wrapper.text()).toContain('联网搜索最新行情')
    expect(wrapper.text()).not.toContain('**')
    expect(wrapper.find('.bold').exists()).toBe(true)
    expect(wrapper.find('.bullet').exists()).toBe(true)
  })

  test('缓存命中率按输入 token 计算', () => {
    const stats = {
      promptTokens: 200,
      cachedTokens: 50,
      completionTokens: 0,
      contextTokens: 0,
      durationMs: 0,
      tools: []
    }
    expect(cacheHitRate(stats)).toBe(25)
    expect(cacheHitRate({ ...stats, promptTokens: 0 })).toBe(0)
  })

  test('输出速度按输出 token / 秒计算', () => {
    const stats = {
      promptTokens: 0,
      cachedTokens: 0,
      completionTokens: 50,
      contextTokens: 0,
      durationMs: 2000,
      tools: []
    }
    expect(tokensPerSecond(stats)).toBe(25)
    expect(formatTokenRate(stats)).toBe('25.0')
    expect(
      tokensPerSecond({
        promptTokens: 0,
        cachedTokens: 0,
        completionTokens: 0,
        contextTokens: 0,
        durationMs: 0,
        tools: []
      })
    ).toBe(0)
  })

  test('点击 token/s 按钮在弹窗中查看明细，输入框内不展开', async () => {
    const stats = {
      promptTokens: 200,
      completionTokens: 80,
      cachedTokens: 50,
      contextTokens: 0,
      durationMs: 2000,
      tools: []
    }
    const wrapper = mount(RunDetailsPanel, {
      props: { stats },
      attachTo: document.body
    })

    // 按钮只显示速度，不显示总 token，也不在输入框内展开明细。
    expect(wrapper.text()).toContain('40.0 t/s')
    expect(wrapper.text()).not.toContain('280 tokens')
    expect(wrapper.text()).not.toContain('输入 Token')

    await wrapper.find('.speed-button').trigger('click')
    await nextTick()

    const bodyText = document.body.textContent ?? ''
    expect(bodyText).toContain('对话详情')
    expect(bodyText).toContain('输入 Token')
    expect(bodyText).toContain('输出 Token')
    expect(bodyText).toContain('缓存命中')
    expect(bodyText).toContain('缓存命中率')
    expect(bodyText).toContain('总 Token')
    expect(bodyText).toContain('280')

    wrapper.unmount()
  })

  test('工具记录展示具体工具、参数与返回结果', async () => {
    const record = {
      name: 'web_search',
      arguments: '{"query":"铝板价格"}',
      result: '找到 3 条结果',
      finished: true
    }
    const wrapper = mount(ToolCallTile, { props: { record } })

    expect(wrapper.text()).toContain('web_search')
    expect(wrapper.text()).toContain('已完成')
    expect(wrapper.find('.collapsible').classes()).not.toContain('open')

    await wrapper.find('.header').trigger('click')
    await flushPromises()
    expect(wrapper.find('.collapsible').classes()).toContain('open')
    expect(wrapper.text()).toContain('"query"')
    expect(wrapper.text()).toContain('找到 3 条结果')
  })
})
