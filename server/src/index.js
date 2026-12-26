import os from 'node:os';
import path from 'node:path';
import { fileURLToPath } from 'node:url';
import { createSummerServer } from './app.js';

const __dirname = path.dirname(fileURLToPath(import.meta.url));
const port = Number(process.env.PORT || 8787);
const host = process.env.HOST || '0.0.0.0';
const dbPath = process.env.DB_PATH || path.resolve(__dirname, '../data/summer.sqlite');

const app = createSummerServer({ dbPath, host, port });
const addr = await app.start();

console.log(`[Summer] 实时聊天服务已启动（SQLite: ${dbPath}）`);
console.log(`  本机访问:   http://127.0.0.1:${addr.port}/`);
for (const [name, addrs] of Object.entries(os.networkInterfaces())) {
  for (const a of addrs || []) {
    if (a.family === 'IPv4' && !a.internal) {
      console.log(`  局域网访问: http://${a.address}:${addr.port}/  (真机可用，网卡 ${name})`);
    }
  }
}
console.log('  WebSocket:  ws://<上述地址>/ws');

async function shutdown(signal) {
  console.log(`\n[Summer] 收到 ${signal}，正在关闭服务...`);
  await app.close();
  process.exit(0);
}
process.on('SIGINT', () => shutdown('SIGINT'));
process.on('SIGTERM', () => shutdown('SIGTERM'));
