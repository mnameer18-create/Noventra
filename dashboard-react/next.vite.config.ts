import {defineConfig} from 'vite';
import react from '@vitejs/plugin-react';
import {resolve} from 'node:path';
// The clickable sample of the next modules, as one script and one stylesheet. scripts/next-sample.mjs puts them in one page.
export default defineConfig({plugins:[react()],define:{'process.env.NODE_ENV':JSON.stringify('production')},build:{outDir:resolve(__dirname,'../.noventra-next-build'),emptyOutDir:true,cssCodeSplit:false,lib:{entry:resolve(__dirname,'src/next-preview.tsx'),name:'NoventraNext',formats:['iife'],fileName:()=>'next.js',cssFileName:'next'}}});
