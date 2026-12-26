// 端到端测试主机编排器：启动真实聊天后端，并以 Bob 身份用真实 WebSocket 扮演另一台设备。
// XCUITest 只负责驱动模拟器中 Alice 的纯 UI 操作（不在测试 Runner 内做网络请求，保证 XCTest 正常退出）。
import http from 'node:http';
import fs from 'node:fs';
import WebSocket from 'ws';
import { createSummerServer } from '../src/app.js';

const PORT = Number(process.env.PORT || 18987);
const CTRL_PORT = Number(process.env.CTRL_PORT || PORT + 1);
const DB_PATH = process.env.DB_PATH || ':memory:';
const VERDICT_PATH = process.env.VERDICT_PATH || '';
const HOST = '127.0.0.1';

const sleep = (ms) => new Promise(r => setTimeout(r, ms));

const app = createSummerServer({ dbPath: DB_PATH, host: HOST, port: PORT });
await app.start();
const base = `http://${HOST}:${PORT}`;

async function req(method, path, body, token) {
  const res = await fetch(base + path, {
    method,
    headers: { 'Content-Type': 'application/json', ...(token ? { Authorization: `Bearer ${token}` } : {}) },
    body: body !== undefined ? JSON.stringify(body) : undefined,
  });
  const data = await res.json();
  return { status: res.status, data };
}

const aliceReg = await req('POST', '/api/v1/auth/register', { email: 'alice_ui@test.com', password: 'Passw0rdA', nickname: 'AliceUI', avatarEmoji: '🦮' });
const bobReg = await req('POST', '/api/v1/auth/register', { email: 'bob_ui@test.com', password: 'Passw0rdB', nickname: 'BobUI', avatarEmoji: '🐕' });
const alice = aliceReg.data;
const bob = bobReg.data;

// Bob 的真实 WebSocket 连接（代表另一台手机 B）
const bobEvents = [];
let bobWsConnected = false;
const bobWs = new WebSocket(`ws://${HOST}:${PORT}/ws?token=${encodeURIComponent(bob.token)}`);
bobWs.on('open', () => { bobWsConnected = true; });
bobWs.on('message', (raw) => {
  try { bobEvents.push(JSON.parse(raw.toString())); } catch {}
});

const checks = [];
function record(ok, label) {
  checks.push({ ok, label });
  console.log(`[Bob-Bot] ${ok ? '✔' : '✘'} ${label}`);
  if (!ok) throw new Error(label);
}

async function writeVerdict(ok, error) {
  if (!VERDICT_PATH) return;
  fs.writeFileSync(VERDICT_PATH, JSON.stringify({ ok, error: error || null, checks }, null, 2));
}

async function pollUntil(label, timeoutMs, predicate) {
  const deadline = Date.now() + timeoutMs;
  while (Date.now() < deadline) {
    try {
      const value = await predicate();
      if (value) return value;
    } catch {}
    await sleep(80);
  }
  throw new Error(`超时：${label}`);
}

function aliceSentMessageInDB(bodyText) {
  const row = app.store.db.prepare(
    "SELECT * FROM messages WHERE body = ? AND sender_id = ? ORDER BY created_at DESC LIMIT 1"
  ).get(bodyText, alice.user.id);
  return row || null;
}

async function runScenario() {
  // 1. 等 Alice 的 App 登录并连上 WebSocket，给她发好友申请
  await pollUntil('Alice 的 App WebSocket 上线', 45_000, () => app.hub.isOnline(alice.user.id) && bobWsConnected);
  await sleep(1200); // 给 UI 切入消息 Tab 留出稳定窗口

  const fr = await req('POST', '/api/v1/friend-requests', { userId: alice.user.id }, bob.token);
  record(fr.status === 201, 'Bob 向 Alice 发起好友申请成功（201）');

  // 2. 等 Alice 在 App 里点同意、打字并发来私聊消息
  const dmRow = await pollUntil('Alice 在 UI 中发送私聊消息', 45_000, () => aliceSentMessageInDB('Hello Bob, from Alice UI'));
  const dmId = dmRow.conversation_id;
  const dmKind = app.store.getConversation(dmId)?.kind;
  record(dmKind === 'dm', 'Alice UI 发来的消息位于单聊(dm)会话');

  await pollUntil('Bob 的实时 WebSocket 收到 Alice 私聊消息', 5_000, () =>
    bobEvents.some(e => e.type === 'new_message' && e.message?.conversationId === dmId && e.message?.body === 'Hello Bob, from Alice UI')
  );
  record(true, 'Bob 的真实 WebSocket 实时收到了 Alice 在 App 键盘输入并发送的消息');

  // 3. Bob 回复一条私聊，触发 Alice 端 WebSocket 实时上屏
  const reply = await req('POST', `/api/v1/conversations/${dmId}/messages`, { body: 'Hi Alice, WS push works!' }, bob.token);
  record(reply.status === 201, 'Bob 发送私聊回复成功');

  // 4. 等 Alice 在 UI 建群并发送群消息
  const groupRow = await pollUntil('Alice 在 UI 建群并发送群消息', 50_000, () => aliceSentMessageInDB('Group hello from Alice'));
  const groupConv = app.store.getConversation(groupRow.conversation_id);
  record(groupConv?.kind === 'group', 'Alice 发出的第二条目标消息位于群聊(group)会话');

  await pollUntil('Bob 的实时 WebSocket 收到群消息', 5_000, () =>
    bobEvents.some(e => e.type === 'new_message' && e.message?.conversationId === groupRow.conversation_id && e.message?.body === 'Group hello from Alice' && e.message?.senderName === 'AliceUI')
  );
  record(true, 'Bob 的真实 WebSocket 实时收到了群消息且 conversationId 匹配');

  await writeVerdict(true);
  console.log('[Bob-Bot] 全部端到端实时交互验证完成 ✅');
}

const ctrl = http.createServer((req, res) => {
  res.setHeader('Content-Type', 'application/json; charset=utf-8');
  res.end(JSON.stringify({ ok: true, bobWsConnected }));
});

let finished = false;
async function shutdown(code) {
  if (finished) return;
  finished = true;
  try { bobWs.terminate(); } catch {}
  ctrl.close(() => {});
  await app.close();
  process.exit(code);
}

process.on('SIGTERM', () => shutdown(0));
process.on('SIGINT', () => shutdown(1));

await new Promise(resolve => ctrl.listen(CTRL_PORT, HOST, resolve));
console.log(`[Bob-Bot] 测试后端已就绪 http://${HOST}:${PORT}，控制口 ${CTRL_PORT}`);

runScenario()
  .then(() => {
    // 保持后端与 WS 存活，由外层脚本在 XCUITest 完全退出后统一回收，避免收尾阶段连接重置
    console.log('[Bob-Bot] 后端保持运行，等待外层测试脚本回收。');
  })
  .catch(async (err) => {
    console.error('[Bob-Bot] 验证失败：', err);
    await writeVerdict(false, String(err.message || err));
    shutdown(1);
  });
