import { defineConfig } from 'vitest/config';

export default defineConfig({
  // 상대 경로로 빌드 → 도메인 루트가 아닌 하위 폴더에 올려도 동작
  base: './',
  server: { port: 8000, strictPort: true },
  preview: { port: 8000, strictPort: true },
  build: {
    target: 'es2022',
    sourcemap: true,
    // 악보 엔진(OSMD, 약 1.1MB)은 악보 파일을 열 때만 따로 불러오므로 경고 한도를 그에 맞춤
    chunkSizeWarningLimit: 1200,
    // 테스트 봇(bot.html)도 함께 빌드 — 배포한 사이트에서 혼자 합주방을 시험할 때 씀
    rollupOptions: { input: { main: 'index.html', bot: 'bot.html' } },
  },
  test: { environment: 'node', include: ['tests/**/*.test.ts'] },
});
