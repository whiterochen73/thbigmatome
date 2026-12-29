// 合言葉の画面のブラウザの試験。部品は cost-tool/package.json の @playwright/test を使う（server/ に依存を足さない）。
// コンテナが要るので、直接ではなく ../run_browser.py から起こす
const os = require('node:os')
const path = require('node:path')
const { defineConfig } = require('@playwright/test')

module.exports = defineConfig({
  testDir: __dirname,
  testMatch: '*.spec.js',
  forbidOnly: true,
  workers: 1,
  reporter: 'list',
  outputDir: process.env.GATE_OUTPUT || path.join(os.tmpdir(), 'cost-gate-results'),
  use: { ignoreHTTPSErrors: true, launchOptions: { args: ['--host-resolver-rules=MAP thbig.fun 127.0.0.1'] } },
  projects: [
    { name: 'sp390', use: { viewport: { width: 390, height: 844 }, isMobile: true, hasTouch: true } },
    { name: 'pc1440', use: { viewport: { width: 1440, height: 900 } } },
  ],
})
