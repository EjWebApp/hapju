import { defineConfig } from 'vitest/config';

export default defineConfig({
  // 상대 경로로 빌드 → 도메인 루트가 아닌 하위 폴더에 올려도 동작
  base: './',
  server: { port: 8000, strictPort: false },
  preview: { port: 8000 },
  build: { target: 'es2022', sourcemap: true },
  test: { environment: 'node', include: ['tests/**/*.test.ts'] },
});
