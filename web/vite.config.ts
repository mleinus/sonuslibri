import { defineConfig } from 'vitest/config'
import { svelte } from '@sveltejs/vite-plugin-svelte'

// `npm run dev` serves the page with live reload and passes /api on to a running
// `sonuslibri serve` (SONUSLIBRI, default http://127.0.0.1:8080). The server refuses requests
// whose Host and Origin aren't its own, so both are rewritten to the target's.
const target = process.env.SONUSLIBRI ?? 'http://127.0.0.1:8080'

export default defineConfig({
  plugins: [svelte()],
  build: { outDir: 'dist', emptyOutDir: true, target: 'es2023', sourcemap: false },
  server: {
    proxy: {
      '/api': { target, changeOrigin: true, headers: { origin: target } },
    },
  },
  test: { environment: 'node', include: ['src/**/*.test.ts'] },
})
