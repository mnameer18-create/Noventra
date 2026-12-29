"""Builds the Operational Risk sample as one self-contained page: python3 scripts/build-orm-sample.py OUT.html"""
import subprocess,sys,pathlib,tempfile,re
R=pathlib.Path(__file__).resolve().parents[1];out=pathlib.Path(sys.argv[1]).resolve();t=tempfile.mkdtemp()
cfg=R/'.orm.config.mjs';cfg.write_text("import react from '@vitejs/plugin-react';export default{plugins:[react()],logLevel:'warn',define:{'process.env.NODE_ENV':'\"production\"'},build:{outDir:%r,emptyOutDir:true,copyPublicDir:false,lib:{entry:'src/orm-preview.tsx',formats:['iife'],name:'Orm',fileName:()=>'a.js',cssFileName:'a'}}}"%t)
try: subprocess.run(['npx','vite','build','--config',str(cfg)],cwd=R,check=True)
finally: cfg.unlink()
rd=lambda p:pathlib.Path(p).read_text();js=lambda s:s.replace('</script','<\\/script');M=R.parent/'modules'
out.write_text('<!DOCTYPE html>\n<html lang="en"><head><meta charset="utf-8"><meta name="viewport" content="width=device-width,initial-scale=1"><title>Noventra Operational Risk screens</title><style>'+rd(t+'/a.css')+rd(M/'dark.css')+'body{margin:0}</style><script>'+js(rd(M/'theme.js'))+'</script><script>'+js(rd(M/'brand.js'))+'</script></head><body><div id="root"></div><script>'+js(rd(t+'/a.js'))+'</script></body></html>');print(out.stat().st_size)
