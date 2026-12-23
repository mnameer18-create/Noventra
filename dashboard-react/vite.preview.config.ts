import {defineConfig} from 'vite';
import react from '@vitejs/plugin-react';
import {resolve} from 'node:path';

/** Compile dashboard-react/preview.html as a static, synthetic-only page.
 * No imports or network calls to Supabase are present in src/preview.tsx. */
export default defineConfig({
 plugins:[react()],
 base:'./',
 build:{
  outDir:resolve(__dirname,'../.noventra-preview-build'),
  emptyOutDir:true,
  copyPublicDir:false,
  assetsDir:'preview-assets',
  rollupOptions:{input:resolve(__dirname,'preview.template.html')}
 }
});
