// @vitest-environment jsdom
import { mount } from '@vue/test-utils'
import { expect, test } from 'vitest'
import AppIcon from '@renderer/components/icons/AppIcon.vue'

test('本地 SVG 图标可以从资源中加载', () => {
  const wrapper = mount(AppIcon, { props: { name: 'message', size: 20 } })
  expect(wrapper.find('.app-icon').exists()).toBe(true)
  expect(wrapper.find('.app-icon').attributes('style')).toContain('mask-image')
})
