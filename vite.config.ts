import tailwindcss from '@tailwindcss/vite';
import react from '@vitejs/plugin-react';
import fs from 'fs';
import path from 'path';
import {defineConfig} from 'vite';

export default defineConfig(() => {
  return {
    plugins: [
      react(),
      tailwindcss(),
      {
        name: 'bat-scripts-virtual',
        resolveId(id: string) {
          if (id === 'virtual:bat-scripts') {
            return '\0virtual:bat-scripts';
          }
          return null;
        },
        load(id: string) {
          if (id !== '\0virtual:bat-scripts') {
            return null;
          }
          const readBat = (filename: string) => {
            const fullPath = path.resolve(__dirname, 'public', filename);
            let buf = fs.readFileSync(fullPath);
            // Strip UTF-8 BOM if present and enforce strict CRLF line endings
            if (buf.length >= 3 && buf[0] === 0xef && buf[1] === 0xbb && buf[2] === 0xbf) {
              buf = buf.subarray(3);
            }
            const normalized = buf
              .toString('utf8')
              .replace(/\r\n/g, '\n')
              .replace(/\r/g, '\n')
              .replace(/\n/g, '\r\n');
            const outBuf = Buffer.from(normalized, 'utf8');
            return {
              base64: outBuf.toString('base64'),
              bytes: outBuf.length,
            };
          };
          const studio = readBat('youtube_tv_studio.bat');
          const downloader = readBat('youtube_tv_downloader.bat');
          return [
            `export const studioBase64 = ${JSON.stringify(studio.base64)};`,
            `export const studioBytes = ${studio.bytes};`,
            `export const downloaderBase64 = ${JSON.stringify(downloader.base64)};`,
            `export const downloaderBytes = ${downloader.bytes};`,
          ].join('\n');
        },
        configureServer(server) {
          server.middlewares.use((req, res, next) => {
            const reqPath = (req.url || '').split('?')[0];
            if (reqPath === '/youtube_tv_studio.bat' || reqPath === '/youtube_tv_downloader.bat') {
              const filename = reqPath.slice(1);
              const fullPath = path.resolve(__dirname, 'public', filename);
              if (fs.existsSync(fullPath)) {
                const buf = fs.readFileSync(fullPath);
                res.setHeader('Content-Type', 'application/octet-stream');
                res.setHeader('Content-Disposition', `attachment; filename="${filename}"`);
                res.setHeader('X-Content-Type-Options', 'nosniff');
                res.setHeader('Content-Length', String(buf.length));
                res.end(buf);
                return;
              }
            }
            next();
          });
        },
      },
      // Copies src/assets into dist/ so root-relative URLs like
      // "/src/assets/images/..." (e.g. generate_image output) still resolve
      // in production builds. Do not remove.
      {
        name: 'copy-unbundled-src-assets',
        apply: 'build',
        closeBundle(error?: Error): void {
          if (error) {
            return;
          }
          const distDir = path.resolve(__dirname, 'dist');
          const srcAssets = path.resolve(__dirname, 'src/assets');
          const distAssets = path.resolve(distDir, 'src/assets');
          if (fs.existsSync(distDir) && fs.existsSync(srcAssets)) {
            fs.cpSync(srcAssets, distAssets, {recursive: true, force: true});
          }
        },
      },
    ],
    // Pre-bundle pre-installed React hook libraries at boot so lazy discovery
    // with HMR disabled cannot split React across mismatched .vite/deps hashes.
    optimizeDeps: {
      include: ['react', 'react-dom', 'react-dom/client', 'lucide-react'],
    },
    resolve: {
      dedupe: ['react', 'react-dom'],
      alias: {
        '@': path.resolve(__dirname, '.'),
      },
    },
    server: {
      // HMR is disabled in AI Studio via DISABLE_HMR env var.
      // Do not modify—file watching is disabled to prevent flickering during agent edits.
      hmr: process.env.DISABLE_HMR !== 'true',
      // Disable file watching when DISABLE_HMR is true to save CPU during agent edits.
      watch: process.env.DISABLE_HMR === 'true' ? null : {},
    },
  };
});
