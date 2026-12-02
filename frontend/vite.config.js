import { defineConfig } from 'vite';
import react from '@vitejs/plugin-react';
export default defineConfig({plugins:[react()],server:{proxy:{'/api':process.env.VITE_API_TARGET||'http://localhost:8000','/variant':{target:process.env.VITE_VARIANT_TARGET||'http://localhost:3000',rewrite:path=>path.replace(/^\/variant/,'')}}}});
