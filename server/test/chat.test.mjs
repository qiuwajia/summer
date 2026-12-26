import { test } from 'node:test';
import assert from 'node:assert/strict';
import { mkdtempSync, rmSync } from 'node:fs';
import { tmpdir } from 'node:os';
import path from 'node:path';
import WebSocket from 'ws';
import { createSummerServer } from '../src/app.js';

class WSTestClient {
  waitFor(predicate, timeoutMs = 3000) {
    const existing = this.events.find(predicate);
    if (existing) return Promise.resolve(existing);
    return new Promise((resolve, reject) => {
      const entry = { predicate, resolve, timer: null };
      entry.timer = setTimeout(() => {
        this.waiters = this.waiters.filter(x => x !== entry);
        reject(new Error(`WS 等待事件超时，已收到: ${JSON.stringify(this.events.map(e => e.type))}`));
      }, timeoutMs);
      this.waiters.push(entry);
    });
  }

  close() {
    if (this.ws) this.ws.close();
  }
}

async function bootServer(dbPath) {
  const app = createSummerServer({ dbPath, host: '127.0.0.1', port: 0 });
  const { port } = await app.start();
  const base = `http://127.0.0.1:${port}`;
  async function req(method, pathname, { token, body } = {}) {
    const res = await fetch(base + pathname, {
      method,
      headers: {
        ...(body !== undefined ? { 'Content-Type': 'application/json' } : {}),
        ...(token ? { Authorization: `Bearer ${token}` } : {}),
      },
      body: body !== undefined ? JSON.stringify(body) : undefined,
    });
    const data = await res.json();
    return { status: res.status, data };
  }
  async function openWS(token, mode = 'query') {
    let url = `ws://127.0.0.1:${port}/ws`;
    let opts = {};
    if (mode === 'query') url += `?token=${encodeURIComponent(token)}`;
    else opts = { headers: { Authorization: `Bearer ${token}` } };
    const client = Object.create(WSTestClient.prototype);
    client.events = [];
    client.waiters = [];
    client.opened = new Promise((resolve, reject) => {
      client.ws = new WebSocket(url, opts);
      client.ws.on('open', resolve);
      client.ws.on('error', reject);
      client.ws.on('message', (raw) => {
        const data = JSON.parse(raw.toString());
        client.events.push(data);
        for (const w of [...client.waiters]) {
          if (w.predicate(data)) {
            clearTimeout(w.timer);
            client.waiters = client.waiters.filter(x => x !== w);
            w.resolve(data);
          }
        }
      });
    });
    await client.opened;
    await client.waitFor(e => e.type === 'ready');
    return client;
  }
  async function register(email, password, nickname) {
    const r = await req('POST', '/api/v1/auth/register', { body: { email, password, nickname } });
    assert.equal(r.status, 201, JSON.stringify(r.data));
    return r.data;
  }
  return { app, base, port, req, openWS, register };
}

test('认证：邮箱+密码校验、哈希存储、令牌会话与注销', async (t) => {
  const s = await bootServer(':memory:');
  t.after(() => s.app.close());

  const health = await s.req('GET', '/api/v1/health');
  assert.equal(health.status, 200);
  assert.equal(health.data.ok, true);

  assert.equal((await s.req('POST', '/api/v1/auth/register', { body: { email: 'bad', password: '123456', nickname: '坏邮箱' } })).status, 400);
  assert.equal((await s.req('POST', '/api/v1/auth/register', { body: { email: 'a@test.com', password: '123', nickname: '短密码' } })).status, 400);

  const a = await s.register('Warren@Example.com', 'secret123', 'Warren');
  assert.ok(a.token.length >= 32);
  assert.equal(a.user.email, 'warren@example.com');
  assert.equal(a.user.password, undefined);

  // 检查数据库里密码不是明文
  const hashRow = s.app.store.db.prepare('SELECT password_hash FROM users WHERE id = ?').get(a.user.id);
  assert.ok(hashRow.password_hash.startsWith('scrypt$'));
  assert.ok(!hashRow.password_hash.includes('secret123'));

  assert.equal((await s.req('POST', '/api/v1/auth/register', { body: { email: 'warren@example.com', password: 'secret123', nickname: '重复' } })).status, 409);
  assert.equal((await s.req('POST', '/api/v1/auth/login', { body: { email: 'warren@example.com', password: 'wrong-pass' } })).status, 401);
  const login = await s.req('POST', '/api/v1/auth/login', { body: { email: 'WARREN@example.com', password: 'secret123' } });
  assert.equal(login.status, 200);

  assert.equal((await s.req('GET', '/api/v1/me')).status, 401);
  const me = await s.req('GET', '/api/v1/me', { token: a.token });
  assert.equal(me.data.user.nickname, 'Warren');

  await s.req('POST', '/api/v1/auth/logout', { token: login.data.token });
  assert.equal((await s.req('GET', '/api/v1/me', { token: login.data.token })).status, 401);

  // 无效 WS token 握手被拒绝
  await assert.rejects(new Promise((resolve, reject) => {
    const bad = new WebSocket(`ws://127.0.0.1:${s.port}/ws?token=invalid`);
    bad.on('open', () => reject(new Error('不应连接成功')));
    bad.on('unexpected-response', (_, res) => reject(new Error(`status ${res.statusCode}`)));
    bad.on('error', err => reject(err));
  }));
});

test('好友关系与单聊：WebSocket 实时推送、双向申请自动通过、多设备同步、未读数', async (t) => {
  const s = await bootServer(':memory:');
  const sockets = [];
  t.after(async () => { sockets.forEach(ws => ws.close()); await s.app.close(); });

  const a = await s.register('a@test.com', 'passwordA', '阿牛');
  const b = await s.register('b@test.com', 'passwordB', '小满');
  const wsA = await s.openWS(a.token, 'header'); sockets.push(wsA);
  const wsA2 = await s.openWS(a.token, 'query'); sockets.push(wsA2);
  const wsB = await s.openWS(b.token); sockets.push(wsB);

  // A 搜索 B
  const search = await s.req('GET', '/api/v1/users/search?q=小满', { token: a.token });
  assert.equal(search.data.users.length, 1);
  assert.equal(search.data.users[0].relation, 'none');

  // 非好友直接发私聊被拒
  assert.equal((await s.req('POST', '/api/v1/conversations/dm', { token: a.token, body: { userId: b.user.id } })).status, 403);

  // A 发好友申请，B 未轮询，WS 实时收到
  const fr = await s.req('POST', '/api/v1/friend-requests', { token: a.token, body: { userId: b.user.id } });
  assert.equal(fr.status, 201);
  const bPush = await wsB.waitFor(e => e.type === 'friend_request');
  assert.equal(bPush.request.user.nickname, '阿牛');

  // 发起人不能替对方同意
  assert.equal((await s.req('POST', `/api/v1/friend-requests/${fr.data.request.id}/accept`, { token: a.token })).status, 403);

  // B 同意 → 双方 WS 收到 friend_accepted 与 conversation_added
  const acc = await s.req('POST', `/api/v1/friend-requests/${fr.data.request.id}/accept`, { token: b.token });
  assert.equal(acc.status, 200);
  const convId = acc.data.conversationId;
  const [aAccepted, bAccepted] = await Promise.all([
    wsA.waitFor(e => e.type === 'friend_accepted'),
    wsB.waitFor(e => e.type === 'friend_accepted'),
  ]);
  assert.equal(aAccepted.friend.nickname, '小满');
  assert.equal(bAccepted.friend.nickname, '阿牛');
  await wsA2.waitFor(e => e.type === 'friend_accepted'); // 第二台设备同步

  // 双方好友列表与会话一致
  assert.equal((await s.req('GET', '/api/v1/friends', { token: a.token })).data.friends.length, 1);
  assert.equal((await s.req('GET', '/api/v1/friends', { token: b.token })).data.friends.length, 1);
  const aConvs = await s.req('GET', '/api/v1/conversations', { token: a.token });
  assert.equal(aConvs.data.conversations[0].kind, 'dm');
  assert.equal(aConvs.data.conversations[0].title, '小满');
  assert.equal(aConvs.data.conversations[0].id, convId);

  // A 发消息，B 的 WebSocket 实时收到
  const msg1 = await s.req('POST', `/api/v1/conversations/${convId}/messages`, { token: a.token, body: { body: '周六滨江一起遛狗吗？' } });
  assert.equal(msg1.status, 201);
  const bGot = await wsB.waitFor(e => e.type === 'new_message' && e.message.body === '周六滨江一起遛狗吗？');
  assert.equal(bGot.message.senderName, '阿牛');

  // B 回复，A 两台在线设备都收到
  await s.req('POST', `/api/v1/conversations/${convId}/messages`, { token: b.token, body: { body: '好呀，带上可乐！' } });
  await wsA.waitFor(e => e.type === 'new_message' && e.message.body === '好呀，带上可乐！');
  await wsA2.waitFor(e => e.type === 'new_message' && e.message.body === '好呀，带上可乐！');

  // 未读数：A 收到 1 条未读，A 标记已读后归零
  const aBeforeRead = await s.req('GET', '/api/v1/conversations', { token: a.token });
  assert.equal(aBeforeRead.data.conversations[0].unreadCount, 1);
  await s.req('POST', `/api/v1/conversations/${convId}/read`, { token: a.token });
  const aAfterRead = await s.req('GET', '/api/v1/conversations', { token: a.token });
  assert.equal(aAfterRead.data.conversations[0].unreadCount, 0);
  assert.equal(aAfterRead.data.conversations[0].lastMessage.senderName, '小满');
  assert.ok(aAfterRead.data.conversations[0].lastMessage.senderEmoji);

  // 历史消息查询与角色顺序
  const history = await s.req('GET', `/api/v1/conversations/${convId}/messages`, { token: a.token });
  assert.equal(history.data.messages.length, 2);
  assert.equal(history.data.messages[0].body, '周六滨江一起遛狗吗？');

  // 好友反向互加自动同意场景：A 申请 B 已是好友返回 409；新用户 C 双向申请
  assert.equal((await s.req('POST', '/api/v1/friend-requests', { token: a.token, body: { userId: b.user.id } })).status, 409);
});

test('群聊：建群实时通知、群成员广播、非成员越权隔离、邀请入群', async (t) => {
  const s = await bootServer(':memory:');
  const sockets = [];
  t.after(async () => { sockets.forEach(ws => ws.close()); await s.app.close(); });

  const a = await s.register('owner@test.com', 'passwordA', '群主A');
  const b = await s.register('b@test.com', 'passwordB', '好友B');
  const c = await s.register('c@test.com', 'passwordC', '好友C');
  const d = await s.register('d@test.com', 'passwordD', '路人D');

  for (const u of [b, c]) {
    const fr = await s.req('POST', '/api/v1/friend-requests', { token: a.token, body: { userId: u.user.id } });
    await s.req('POST', `/api/v1/friend-requests/${fr.data.request.id}/accept`, { token: u.token });
  }
  const wsA = await s.openWS(a.token); sockets.push(wsA);
  const wsB = await s.openWS(b.token); sockets.push(wsB);
  const wsC = await s.openWS(c.token); sockets.push(wsC);

  // 非好友不能选进群成员
  const badGroup = await s.req('POST', '/api/v1/conversations/group', { token: a.token, body: { title: '测试群', memberIds: [b.user.id, d.user.id] } });
  assert.equal(badGroup.status, 400);

  const g = await s.req('POST', '/api/v1/conversations/group', { token: a.token, body: { title: '徐汇滨江遛狗群', memberIds: [b.user.id, c.user.id] } });
  assert.equal(g.status, 201);
  const gid = g.data.conversation.id;
  assert.equal(g.data.conversation.memberCount, 3);

  // B 与 C 被拉群后立刻收到 WS 推送（无需刷新页面）
  await Promise.all([
    wsB.waitFor(e => e.type === 'conversation_added' && e.conversationId === gid),
    wsC.waitFor(e => e.type === 'conversation_added' && e.conversationId === gid),
  ]);

  // 非群成员 D 读写群消息均被拒绝
  assert.equal((await s.req('GET', `/api/v1/conversations/${gid}/messages`, { token: d.token })).status, 403);
  assert.equal((await s.req('POST', `/api/v1/conversations/${gid}/messages`, { token: d.token, body: { body: '潜入' } })).status, 403);

  // C 发群消息，A 和 B 实时收到，C 自己不产生未读
  await s.req('POST', `/api/v1/conversations/${gid}/messages`, { token: c.token, body: { body: '我到了北门草坪！' } });
  const gotA = await wsA.waitFor(e => e.type === 'new_message' && e.message.body === '我到了北门草坪！');
  const gotB = await wsB.waitFor(e => e.type === 'new_message' && e.message.body === '我到了北门草坪！');
  assert.equal(gotA.message.senderEmoji, c.user.avatarEmoji);
  assert.equal(gotB.message.senderName, '好友C');

  // 双向同时发申请时自动互加 + B 拉自己的好友 D 入群
  const ab = await s.req('POST', '/api/v1/friend-requests', { token: d.token, body: { userId: b.user.id } });
  assert.equal(ab.status, 201);
  await s.req('POST', '/api/v1/friend-requests', { token: b.token, body: { userId: d.user.id } }); // 触发自动互加

  const wsD = await s.openWS(d.token); sockets.push(wsD);
  const inv = await s.req('POST', `/api/v1/conversations/${gid}/invite`, { token: b.token, body: { userIds: [d.user.id] } });
  assert.equal(inv.data.addedCount, 1);
  await wsD.waitFor(e => e.type === 'conversation_added' && e.conversationId === gid);
  assert.equal(inv.data.conversation.memberCount, 4);
});

test('重启持久化：SQLite 落库后重启服务器，好友、会话、历史消息与登录态不丢失', async (t) => {
  const dir = mkdtempSync(path.join(tmpdir(), 'summer-db-test-'));
  t.after(() => rmSync(dir, { recursive: true, force: true }));
  const dbFile = path.join(dir, 'data.sqlite');

  const s1 = createSummerServer({ dbPath: dbFile, host: '127.0.0.1', port: 0 });
  const { port: p1 } = await s1.start();
  const req1 = (m, p, body, token) => fetch(`http://127.0.0.1:${p1}${p}`, {
    method: m,
    headers: { 'Content-Type': 'application/json', ...(token ? { Authorization: `Bearer ${token}` } : {}) },
    body: body ? JSON.stringify(body) : undefined,
  }).then(async r => ({ status: r.status, data: await r.json() }));

  const ra = await req1('POST', '/api/v1/auth/register', { email: 'persist_a@test.com', password: 'pass1234', nickname: '小A' });
  const rb = await req1('POST', '/api/v1/auth/register', { email: 'persist_b@test.com', password: 'pass1234', nickname: '小B' });
  const fr = await req1('POST', '/api/v1/friend-requests', { userId: rb.data.user.id }, ra.data.token);
  const acc = await req1('POST', `/api/v1/friend-requests/${fr.data.request.id}/accept`, {}, rb.data.token);
  await req1('POST', `/api/v1/conversations/${acc.data.conversationId}/messages`, { body: '重启前留下的消息' }, ra.data.token);
  await s1.close();

  // 新实例加载同一个 SQLite 文件
  const s2 = await bootServer(dbFile);
  t.after(() => s2.app.close());
  const meCheck = await s2.req('GET', '/api/v1/me', { token: rb.data.token });
  assert.equal(meCheck.status, 200);
  const convs = await s2.req('GET', '/api/v1/conversations', { token: rb.data.token });
  assert.equal(convs.data.conversations.length, 1);
  assert.equal(convs.data.conversations[0].lastMessage.body, '重启前留下的消息');
  const friends = await s2.req('GET', '/api/v1/friends', { token: rb.data.token });
  assert.equal(friends.data.friends[0].nickname, '小A');
});
