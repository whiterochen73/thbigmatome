import { defineConfig } from '@playwright/test'

export default defineConfig({
  testDir: './test/e2e',
  testMatch: '*.spec.js',
  forbidOnly: true,
  reporter: 'list',
  projects: [
    { name: 'sp390', use: { viewport: { width: 390, height: 844 }, isMobile: true, hasTouch: true } },
    { name: 'pc1440', use: { viewport: { width: 1440, height: 900 } } },
  ],
})
