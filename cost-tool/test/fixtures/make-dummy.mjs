/* 試験用のダミーのカード画像(800x1082 の無地)を作る。本物の画像は repo に入れない */
import { writeFileSync } from 'node:fs'
import { chromium } from '@playwright/test'

const browser = await chromium.launch()
const page = await browser.newPage()
const url = await page.evaluate(() => {
  const c = Object.assign(document.createElement('canvas'), { width: 800, height: 1082 })
  const g = c.getContext('2d')
  g.fillStyle = '#d5dae0'
  g.fillRect(0, 0, 800, 1082)
  g.fillStyle = '#1b2026'
  g.font = '80px sans-serif'
  g.fillText('TEST CARD', 190, 560)
  return c.toDataURL('image/webp', 0.5)
})
await browser.close()
writeFileSync(new URL('./dummy-card.webp', import.meta.url), Buffer.from(url.split(',')[1], 'base64'))
