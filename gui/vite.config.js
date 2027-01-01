import { defineConfig } from "vite";
import react from "@vitejs/plugin-react";

export default defineConfig({
  plugins: [react()],
  clearScreen: false,
  server: { port: 5173, strictPort: true, proxy: { "/api": "http://127.0.0.1:3500" } },
  build: { outDir: "dist", target: ["es2021", "chrome100", "safari14"] },
});
