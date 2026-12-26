import http from 'node:http';
import { readFileSync } from 'node:fs';
import path from 'node:path';
import { fileURLToPath } from 'node:url';
import { Store } from './store.js';
import { RealtimeHub } from './hub.js';

const __dirname = path.dirname(fileURLToPath(import.meta.url));
const PUBLIC_DIR = path.join(__dirname, '..', 'public');
const EMAIL_RE = /^[^\s@]+@[^\s@]+\.[^\s@]+$/;

export function createSummerServer({ dbPath = ':memory:', host = '0.0.0.0', port = 0 } = {}) {
  const store = new Store(dbPath);
  const hub = new RealtimeHub(store);
  // 简单防爆破：每 IP 10 分钟内最多 60 次认证尝试
  const authAttempts = new Map();

  function checkAuthRate(ip) {
    const now = Date.now();
    const list = (authAttempts.get(ip) || []).filter(t => now - t < 10 * 60 * 1000);
    if (list.length >= 60) return false;
    list.push(now);
    authAttempts.set(ip, list);
    return true;
  }

  function notifyFriendRequestChanged(userId) {
    hub.sendToUser(userId, { type: 'friend_request_update', payload: store.listFriendRequests(userId) });
  }

  const server = http.createServer(async (req, res) => {
    try {
      res.setHeader('Access-Control-Allow-Origin', '*');
      res.setHeader('Access-Control-Allow-Methods', 'GET,POST,PATCH,DELETE,OPTIONS');
      res.setHeader('Access-Control-Allow-Headers', 'Content-Type, Authorization');

      if (req.method === 'OPTIONS') {
        res.writeHead(204);
        res.end();
        return;
      }

      const url = new URL(req.url, 'http://localhost');
      const pathname = url.pathname;

      if (pathname === '/' || pathname === '/index.html') {
        res.writeHead(200, { 'Content-Type': 'text/html; charset=utf-8', 'Cache-Control': 'no-store' });
        res.end(readFileSync(path.join(PUBLIC_DIR, 'index.html')));
        return;
      }

      if (!pathname.startsWith('/api/v1/')) {
        return sendError(res, 404, '接口不存在');
      }

      // ---------- 健康检查与认证（无需登录） ----------
      if (pathname === '/api/v1/health' && req.method === 'GET') {
        return sendJson(res, 200, { ok: true, name: 'summer-chat-server', serverTime: Date.now() });
      }

      if (pathname === '/api/v1/auth/register' && req.method === 'POST') {
        if (!checkAuthRate(req.socket.remoteAddress || 'unknown')) {
          return sendError(res, 429, '操作太频繁，请稍后再试');
        }
        const body = await readJson(req);
        const email = String(body.email || '').trim().toLowerCase();
        const password = String(body.password || '');
        const nickname = String(body.nickname || '').trim();
        const avatarEmoji = String(body.avatarEmoji || '🐶').trim().slice(0, 8) || '🐶';
        if (!EMAIL_RE.test(email)) return sendError(res, 400, '请输入有效的邮箱地址');
        if (password.length < 6 || password.length > 128) return sendError(res, 400, '密码长度需为 6–128 位');
        if (nickname.length < 1 || nickname.length > 24) return sendError(res, 400, '昵称长度需为 1–24 个字符');
        if (store.getUserByEmail(email)) return sendError(res, 409, '该邮箱已注册，请直接登录');
        const user = store.createUser({ email, password, nickname, avatarEmoji });
        const token = store.createSession(user.id);
        return sendJson(res, 201, { token, user: store.selfUser(user) });
      }

      if (pathname === '/api/v1/auth/login' && req.method === 'POST') {
        if (!checkAuthRate(req.socket.remoteAddress || 'unknown')) {
          return sendError(res, 429, '操作太频繁，请稍后再试');
        }
        const body = await readJson(req);
        const email = String(body.email || '').trim().toLowerCase();
        const password = String(body.password || '');
        const user = store.getUserByEmail(email);
        if (!user || !store.verifyUserPassword(user, password)) {
          return sendError(res, 401, '邮箱或密码不正确');
        }
        const token = store.createSession(user.id);
        return sendJson(res, 200, { token, user: store.selfUser(user) });
      }

      // ---------- 以下接口均需登录 ----------
      const token = extractBearer(req);
      const me = store.getSessionUser(token);
      if (!me) {
        return sendError(res, 401, '请先登录或登录已过期');
      }

      if (pathname === '/api/v1/auth/logout' && req.method === 'POST') {
        store.deleteSession(token);
        return sendJson(res, 200, { ok: true });
      }

      if (pathname === '/api/v1/me' && req.method === 'GET') {
        return sendJson(res, 200, { user: store.selfUser(me) });
      }

      if (pathname === '/api/v1/me' && req.method === 'PATCH') {
        const body = await readJson(req);
        const patch = {};
        if (body.nickname !== undefined) {
          const nickname = String(body.nickname || '').trim();
          if (nickname.length < 1 || nickname.length > 24) return sendError(res, 400, '昵称长度需为 1–24 个字符');
          patch.nickname = nickname;
        }
        if (body.avatarEmoji !== undefined) {
          patch.avatarEmoji = String(body.avatarEmoji || '🐶').trim().slice(0, 8) || '🐶';
        }
        const updated = store.updateUserProfile(me.id, patch);
        return sendJson(res, 200, { user: store.selfUser(updated) });
      }

      if (pathname === '/api/v1/users/search' && req.method === 'GET') {
        const q = url.searchParams.get('q') || '';
        const rows = store.searchUsers(me.id, q);
        const users = rows.map(u => ({
          ...store.publicUser(u),
          ...store.relationWith(me.id, u.id),
        }));
        return sendJson(res, 200, { users });
      }

      if (pathname === '/api/v1/friends' && req.method === 'GET') {
        const friends = store.listFriends(me.id).map(r => store.friendUser(r));
        return sendJson(res, 200, { friends });
      }

      if (pathname === '/api/v1/friend-requests' && req.method === 'GET') {
        return sendJson(res, 200, store.listFriendRequests(me.id));
      }

      if (pathname === '/api/v1/friend-requests' && req.method === 'POST') {
        const body = await readJson(req);
        const targetId = String(body.userId || '');
        if (!targetId || targetId === me.id) return sendError(res, 400, '不能添加自己为好友');
        const target = store.getUserById(targetId);
        if (!target) return sendError(res, 404, '对方用户不存在');
        if (store.areFriends(me.id, targetId)) return sendError(res, 409, '你们已经是好友啦');

        const existing = store.getPendingRequestBetween(me.id, targetId);
        if (existing && existing.from_user_id === me.id) {
          return sendJson(res, 200, { alreadySent: true, request: { id: existing.id, user: store.publicUser(target), createdAt: existing.created_at } });
        }

        // 对方已向我发过申请：互相添加直接成为好友，并建立单聊会话
        if (existing && existing.to_user_id === me.id) {
          const result = store.acceptFriendRequestTx(existing.id, me.id);
          if (result.error) return sendError(res, result.error, result.message);
          hub.sendToUser(targetId, { type: 'friend_accepted', friend: store.publicUser(me), conversationId: result.conversationId });
          hub.sendToUser(me.id, { type: 'friend_accepted', friend: store.publicUser(target), conversationId: result.conversationId });
          hub.sendToUsers([me.id, targetId], { type: 'conversation_added', conversationId: result.conversationId });
          notifyFriendRequestChanged(me.id);
          notifyFriendRequestChanged(targetId);
          return sendJson(res, 200, {
            autoAccepted: true,
            conversationId: result.conversationId,
            friend: store.friendUser(store.getFriendRow(me.id, targetId)),
          });
        }

        const reqRow = store.createFriendRequest(me.id, targetId);
        const payload = { id: reqRow.id, user: store.publicUser(me), createdAt: reqRow.created_at };
        hub.sendToUser(targetId, { type: 'friend_request', request: payload });
        notifyFriendRequestChanged(me.id);
        return sendJson(res, 201, { request: payload });
      }

      const acceptMatch = pathname.match(/^\/api\/v1\/friend-requests\/([^/]+)\/accept$/);
      if (acceptMatch && req.method === 'POST') {
        const result = store.acceptFriendRequestTx(acceptMatch[1], me.id);
        if (result.error) return sendError(res, result.error, result.message);
        const otherUser = store.getUserById(result.request.from_user_id);
        const mePublic = store.publicUser(store.getUserById(me.id));
        hub.sendToUser(result.request.from_user_id, { type: 'friend_accepted', friend: mePublic, conversationId: result.conversationId });
        hub.sendToUser(me.id, { type: 'friend_accepted', friend: store.publicUser(otherUser), conversationId: result.conversationId });
        hub.sendToUsers([me.id, result.request.from_user_id], { type: 'conversation_added', conversationId: result.conversationId });
        notifyFriendRequestChanged(me.id);
        notifyFriendRequestChanged(result.request.from_user_id);
        return sendJson(res, 200, { ok: true, friend: store.publicUser(otherUser), conversationId: result.conversationId });
      }

      const rejectMatch = pathname.match(/^\/api\/v1\/friend-requests\/([^/]+)\/reject$/);
      if (rejectMatch && req.method === 'POST') {
        const result = store.rejectFriendRequest(rejectMatch[1], me.id);
        if (result.error) return sendError(res, result.error, result.message);
        notifyFriendRequestChanged(me.id);
        notifyFriendRequestChanged(result.request.from_user_id);
        return sendJson(res, 200, { ok: true });
      }

      const unfriendMatch = pathname.match(/^\/api\/v1\/friends\/([^/]+)$/);
      if (unfriendMatch && req.method === 'DELETE') {
        store.removeFriendship(me.id, unfriendMatch[1]);
        return sendJson(res, 200, { ok: true });
      }

      if (pathname === '/api/v1/conversations' && req.method === 'GET') {
        const list = store.listConversationsForUser(me.id).map(r => store.serializeConversation(r, me.id));
        return sendJson(res, 200, { conversations: list });
      }

      if (pathname === '/api/v1/conversations/dm' && req.method === 'POST') {
        const body = await readJson(req);
        const targetId = String(body.userId || '');
        if (!targetId || targetId === me.id) return sendError(res, 400, '无效的聊天对象');
        const target = store.getUserById(targetId);
        if (!target) return sendError(res, 404, '对方用户不存在');
        if (!store.areFriends(me.id, targetId)) {
          return sendError(res, 403, '添加对方为好友后才能私聊');
        }
        const convId = store.ensureDirectConversation(me.id, targetId);
        hub.sendToUsers([me.id, targetId], { type: 'conversation_added', conversationId: convId });
        return sendJson(res, 200, { conversation: store.conversationSummaryFor(convId, me.id) });
      }

      if (pathname === '/api/v1/conversations/group' && req.method === 'POST') {
        const body = await readJson(req);
        const title = String(body.title || '').trim();
        const emoji = String(body.emoji || '🐾').trim().slice(0, 8) || '🐾';
        if (title.length < 1 || title.length > 30) return sendError(res, 400, '群名称长度需为 1–30 个字符');
        if (!Array.isArray(body.memberIds)) return sendError(res, 400, '请选择至少 1 位好友进群');
        const memberIds = [...new Set(body.memberIds.map(String).filter(id => id && id !== me.id))];
        if (memberIds.length < 1 || memberIds.length > 50) return sendError(res, 400, '群成员人数需在 2–51 人之间');
        for (const uid of memberIds) {
          if (!store.getUserById(uid)) return sendError(res, 404, '部分成员用户不存在');
          if (!store.areFriends(me.id, uid)) return sendError(res, 400, '只能从自己的好友中选择群成员');
        }
        const convId = store.createGroupConversation(me.id, title, memberIds, emoji);
        hub.sendToUsers([me.id, ...memberIds], { type: 'conversation_added', conversationId: convId });
        return sendJson(res, 201, { conversation: store.conversationSummaryFor(convId, me.id) });
      }

      const inviteMatch = pathname.match(/^\/api\/v1\/conversations\/([^/]+)\/invite$/);
      if (inviteMatch && req.method === 'POST') {
        const convId = inviteMatch[1];
        const conv = store.getConversation(convId);
        if (!conv || conv.kind !== 'group') return sendError(res, 404, '群聊不存在');
        if (!store.isConversationMember(convId, me.id)) return sendError(res, 403, '你不在该群聊中');
        const body = await readJson(req);
        if (!Array.isArray(body.userIds)) return sendError(res, 400, '参数错误');
        const added = [];
        for (const uid of [...new Set(body.userIds.map(String))]) {
          if (store.getUserById(uid) && store.areFriends(me.id, uid) && !store.isConversationMember(convId, uid)) {
            store.addMember(convId, uid);
            added.push(uid);
          }
        }
        if (added.length) hub.sendToUsers(added, { type: 'conversation_added', conversationId: convId });
        return sendJson(res, 200, { addedCount: added.length, conversation: store.conversationSummaryFor(convId, me.id) });
      }

      const msgMatch = pathname.match(/^\/api\/v1\/conversations\/([^/]+)\/messages$/);
      if (msgMatch && req.method === 'GET') {
        const convId = msgMatch[1];
        if (!store.isConversationMember(convId, me.id)) return sendError(res, 403, '你不在该会话中，无法查看消息');
        const beforeParam = url.searchParams.get('before');
        const before = beforeParam && Number.isFinite(Number(beforeParam)) ? Number(beforeParam) : null;
        const limitParam = Number(url.searchParams.get('limit') || 50);
        const limit = Math.min(Math.max(Number.isFinite(limitParam) ? limitParam : 50, 1), 100);
        const rows = store.listMessages(convId, before, limit);
        return sendJson(res, 200, { messages: rows.map(r => store.serializeMessage(r)) });
      }

      if (msgMatch && req.method === 'POST') {
        const convId = msgMatch[1];
        if (!store.isConversationMember(convId, me.id)) return sendError(res, 403, '你不在该会话中，无法发送消息');
        const body = await readJson(req);
        const text = String(body.body || '').trim();
        if (!text) return sendError(res, 400, '消息内容不能为空');
        if (text.length > 2000) return sendError(res, 400, '单条消息不能超过 2000 字');
        const msg = store.insertMessage(convId, me.id, text);
        const serialized = store.serializeMessage(msg);
        hub.sendToUsers(store.listMemberIds(convId), { type: 'new_message', message: serialized });
        return sendJson(res, 201, { message: serialized });
      }

      const readMatch = pathname.match(/^\/api\/v1\/conversations\/([^/]+)\/read$/);
      if (readMatch && req.method === 'POST') {
        const convId = readMatch[1];
        if (!store.isConversationMember(convId, me.id)) return sendError(res, 403, '你不在该会话中');
        store.markConversationRead(convId, me.id);
        return sendJson(res, 200, { ok: true });
      }

      return sendError(res, 404, '接口不存在');
    } catch (err) {
      if (err && err.httpStatus) return sendError(res, err.httpStatus, err.message);
      console.error('[summer-server] request error:', err);
      return sendError(res, 500, '服务器开小差了，请稍后重试');
    }
  });

  server.on('upgrade', (req, socket, head) => {
    hub.handleUpgrade(req, socket, head);
  });

  return {
    store,
    hub,
    server,
    start() {
      return new Promise((resolve, reject) => {
        server.once('error', reject);
        server.listen(port, host, () => {
          const addr = server.address();
          resolve({ host: addr.address, port: addr.port });
        });
      });
    },
    async close() {
      hub.close();
      await new Promise(resolve => server.close(() => resolve()));
      store.close();
    },
  };
}

function extractBearer(req) {
  const h = req.headers.authorization || '';
  return h.startsWith('Bearer ') ? h.slice(7).trim() : '';
}

function sendJson(res, status, data) {
  if (res.writableEnded) return;
  res.writeHead(status, { 'Content-Type': 'application/json; charset=utf-8', 'Cache-Control': 'no-store' });
  res.end(JSON.stringify(data));
}

function sendError(res, status, message) {
  sendJson(res, status, { error: message });
}

function readJson(req, maxBytes = 256 * 1024) {
  return new Promise((resolve, reject) => {
    let size = 0;
    const chunks = [];
    req.on('data', chunk => {
      size += chunk.length;
      if (size > maxBytes) {
        const err = new Error('请求体过大');
        err.httpStatus = 413;
        reject(err);
        req.destroy();
        return;
      }
      chunks.push(chunk);
    });
    req.on('end', () => {
      if (!chunks.length) return resolve({});
      try {
        const parsed = JSON.parse(Buffer.concat(chunks).toString('utf8'));
        resolve(parsed && typeof parsed === 'object' ? parsed : {});
      } catch {
        const err = new Error('请求 JSON 格式不正确');
        err.httpStatus = 400;
        reject(err);
      }
    });
    req.on('error', reject);
  });
}
