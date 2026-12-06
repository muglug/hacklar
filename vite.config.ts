import { defineConfig } from 'vite';
import react from '@vitejs/plugin-react';
import tailwind from '@tailwindcss/vite';

export default defineConfig(({ isSsrBuild, command }) => ({
  plugins: [react(), tailwind()],
  publicDir: false,
  base: command === 'serve' ? '/' : '/build/',
  server: {
    proxy: {
      '^/app(?:/|$|\\?)': 'http://127.0.0.1:8080',
      '^/(?:me|logout|broadcasting/auth)(?:$|\\?)': 'http://127.0.0.1:8080',
    },
  },
  build: isSsrBuild ? { outDir: 'build/ssr' } : {
    outDir: 'example/public/build',
    manifest: 'manifest.json',
    rolldownOptions: { input: 'resources/js/app.tsx' },
  },
}));
