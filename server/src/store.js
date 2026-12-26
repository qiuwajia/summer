import { DatabaseSync } from 'node:sqlite';
import { randomUUID } from 'node:crypto';
import { mkdirSync } from 'node:fs';
import path from 'node:path';
import { hashPassword, verifyPassword, createToken } from './auth.js';

export class Store {
  constructor(dbPath) {
    if (dbPath !== ':memory:') mkdirSync(path.dirname(dbPath), { recursive: true });
    this.db = new DatabaseSync(dbPath);
    this.db.exec('PRAGMA journal_mode = WAL;');
    this.db.exec('PRAGMA foreign_keys = ON;');
    this.migrate();
  }

  migrate() {
    this.db.exec(`
      CREATE TABLE IF NOT EXISTS users (
        id TEXT PRIMARY KEY,
        email TEXT NOT NULL UNIQUE COLLATE NOCASE,
        password_hash TEXT NOT NULL,
        nickname TEXT NOT NULL,
        avatar_emoji TEXT NOT NULL DEFAULT '🐶',
        created_at INTEGER NOT NULL
      );
      CREATE TABLE IF NOT EXISTS sessions (
        token TEXT PRIMARY KEY,
        user_id TEXT NOT NULL REFERENCES users(id) ON DELETE CASCADE,
        expires_at INTEGER NOT NULL,
        created_at INTEGER NOT NULL
      );
      CREATE INDEX IF NOT EXISTS idx_sessions_user ON sessions(user_id);

      CREATE TABLE IF NOT EXISTS friend_requests (
        id TEXT PRIMARY KEY,
        from_user_id TEXT NOT NULL REFERENCES users(id) ON DELETE CASCADE,
        to_user_id TEXT NOT NULL REFERENCES users(id) ON DELETE CASCADE,
        status TEXT NOT NULL DEFAULT 'pending',
        created_at INTEGER NOT NULL,
        updated_at INTEGER NOT NULL
      );
      CREATE INDEX IF NOT EXISTS idx_fr_to ON friend_requests(to_user_id, status);
      CREATE INDEX IF NOT EXISTS idx_fr_from ON friend_requests(from_user_id, status);

      CREATE TABLE IF NOT EXISTS friendships (
        user_id TEXT NOT NULL REFERENCES users(id) ON DELETE CASCADE,
        friend_id TEXT NOT NULL REFERENCES users(id) ON DELETE CASCADE,
        created_at INTEGER NOT NULL,
        PRIMARY KEY (user_id, friend_id)
      );

      CREATE TABLE IF NOT EXISTS conversations (
        id TEXT PRIMARY KEY,
        kind TEXT NOT NULL CHECK (kind IN ('dm', 'group')),
        title TEXT NOT NULL DEFAULT '',
        emoji TEXT NOT NULL DEFAULT '🐾',
        owner_id TEXT REFERENCES users(id) ON DELETE SET NULL,
        direct_key TEXT UNIQUE,
        last_message_at INTEGER NOT NULL DEFAULT 0,
        created_at INTEGER NOT NULL
      );

      CREATE TABLE IF NOT EXISTS conversation_members (
        conversation_id TEXT NOT NULL REFERENCES conversations(id) ON DELETE CASCADE,
        user_id TEXT NOT NULL REFERENCES users(id) ON DELETE CASCADE,
        joined_at INTEGER NOT NULL,
        last_read_at INTEGER NOT NULL DEFAULT 0,
        PRIMARY KEY (conversation_id, user_id)
      );
      CREATE INDEX IF NOT EXISTS idx_cm_user ON conversation_members(user_id);

      CREATE TABLE IF NOT EXISTS messages (
        id TEXT PRIMARY KEY,
        conversation_id TEXT NOT NULL REFERENCES conversations(id) ON DELETE CASCADE,
        sender_id TEXT NOT NULL REFERENCES users(id) ON DELETE CASCADE,
        body TEXT NOT NULL,
        created_at INTEGER NOT NULL
      );
      CREATE INDEX IF NOT EXISTS idx_msg_conv ON messages(conversation_id, created_at DESC);
    `);
  }

  close() {
    this.db.close();
  }

  tx(fn) {
    this.db.exec('BEGIN IMMEDIATE');
    try {
      const result = fn();
      this.db.exec('COMMIT');
      return result;
    } catch (err) {
      try { this.db.exec('ROLLBACK'); } catch {}
      throw err;
    }
  }

  // ---------- 用户与会话 ----------

  createUser({ email, password, nickname, avatarEmoji }) {
    const id = randomUUID();
    const now = Date.now();
    this.db.prepare(
      'INSERT INTO users (id, email, password_hash, nickname, avatar_emoji, created_at) VALUES (?, ?, ?, ?, ?, ?)'
    ).run(id, email.trim().toLowerCase(), hashPassword(password), nickname, avatarEmoji || '🐶', now);
    return this.getUserById(id);
  }

  getUserByEmail(email) {
    return this.db.prepare('SELECT * FROM users WHERE email = ? COLLATE NOCASE').get(String(email || '').trim());
  }

  getUserById(id) {
    return this.db.prepare('SELECT * FROM users WHERE id = ?').get(id);
  }

  updateUserProfile(id, { nickname, avatarEmoji }) {
    if (nickname !== undefined) {
      this.db.prepare('UPDATE users SET nickname = ? WHERE id = ?').run(nickname, id);
    }
    if (avatarEmoji !== undefined) {
      this.db.prepare('UPDATE users SET avatar_emoji = ? WHERE id = ?').run(avatarEmoji, id);
    }
    return this.getUserById(id);
  }

  verifyUserPassword(user, password) {
    return user ? verifyPassword(password, user.password_hash) : false;
  }

  createSession(userId, ttlMs = 30 * 24 * 3600 * 1000) {
    const token = createToken();
    const now = Date.now();
    this.db.prepare('INSERT INTO sessions (token, user_id, expires_at, created_at) VALUES (?, ?, ?, ?)')
      .run(token, userId, now + ttlMs, now);
    return token;
  }

  getSessionUser(token) {
    if (!token || typeof token !== 'string') return null;
    const row = this.db.prepare(
      'SELECT u.*, s.expires_at AS session_expires_at FROM sessions s JOIN users u ON u.id = s.user_id WHERE s.token = ?'
    ).get(token);
    if (!row) return null;
    if (row.session_expires_at <= Date.now()) {
      this.deleteSession(token);
      return null;
    }
    return row;
  }

  deleteSession(token) {
    this.db.prepare('DELETE FROM sessions WHERE token = ?').run(token);
  }

  searchUsers(meId, query, limit = 30) {
    const q = String(query || '').trim();
    if (!q) {
      return this.db.prepare(
        'SELECT * FROM users WHERE id != ? ORDER BY created_at DESC LIMIT ?'
      ).all(meId, limit);
    }
    const like = `%${q}%`;
    return this.db.prepare(
      'SELECT * FROM users WHERE id != ? AND (nickname LIKE ? OR email LIKE ?) ORDER BY nickname COLLATE NOCASE LIMIT ?'
    ).all(meId, like, like, limit);
  }

  // ---------- 好友关系 ----------

  areFriends(a, b) {
    if (!a || !b || a === b) return false;
    return Boolean(this.db.prepare('SELECT 1 FROM friendships WHERE user_id = ? AND friend_id = ?').get(a, b));
  }

  getFriendRow(userId, friendId) {
    const row = this.db.prepare(
      `SELECT u.*, f.created_at AS friendship_created_at
       FROM friendships f JOIN users u ON u.id = f.friend_id
       WHERE f.user_id = ? AND f.friend_id = ?`
    ).get(userId, friendId);
    return row || null;
  }

  listFriends(userId) {
    return this.db.prepare(
      `SELECT u.*, f.created_at AS friendship_created_at
       FROM friendships f JOIN users u ON u.id = f.friend_id
       WHERE f.user_id = ? ORDER BY u.nickname COLLATE NOCASE`
    ).all(userId);
  }

  getPendingRequestBetween(a, b) {
    return this.db.prepare(
      "SELECT * FROM friend_requests WHERE status = 'pending' AND ((from_user_id = ? AND to_user_id = ?) OR (from_user_id = ? AND to_user_id = ?)) LIMIT 1"
    ).get(a, b, b, a);
  }

  getRequestById(id) {
    return this.db.prepare('SELECT * FROM friend_requests WHERE id = ?').get(id);
  }

  createFriendRequest(fromId, toId) {
    const id = randomUUID();
    const now = Date.now();
    this.db.prepare(
      'INSERT INTO friend_requests (id, from_user_id, to_user_id, status, created_at, updated_at) VALUES (?, ?, ?, ?, ?, ?)'
    ).run(id, fromId, toId, 'pending', now, now);
    return this.getRequestById(id);
  }

  relationWith(meId, otherId) {
    if (this.areFriends(meId, otherId)) return { relation: 'friend', requestId: null };
    const r = this.db.prepare(
      "SELECT id, from_user_id FROM friend_requests WHERE status = 'pending' AND ((from_user_id = ? AND to_user_id = ?) OR (from_user_id = ? AND to_user_id = ?)) LIMIT 1"
    ).get(meId, otherId, otherId, meId);
    if (!r) return { relation: 'none', requestId: null };
    return r.from_user_id === meId
      ? { relation: 'outgoing', requestId: r.id }
      : { relation: 'incoming', requestId: r.id };
  }

  listFriendRequests(userId) {
    const rows = this.db.prepare(
      "SELECT * FROM friend_requests WHERE (to_user_id = ? OR from_user_id = ?) AND status = 'pending' ORDER BY created_at DESC"
    ).all(userId, userId);
    const incoming = [];
    const outgoing = [];
    for (const r of rows) {
      if (r.to_user_id === userId) {
        incoming.push({ id: r.id, user: this.publicUser(this.getUserById(r.from_user_id)), createdAt: r.created_at });
      } else {
        outgoing.push({ id: r.id, user: this.publicUser(this.getUserById(r.to_user_id)), createdAt: r.created_at });
      }
    }
    return { incoming, outgoing };
  }

  acceptFriendRequestTx(requestId, actorId) {
    return this.tx(() => {
      const req = this.getRequestById(requestId);
      if (!req || req.status !== 'pending') return { error: 404, message: '好友申请不存在或已处理' };
      if (req.to_user_id !== actorId) return { error: 403, message: '只能处理发给自己的好友申请' };
      const now = Date.now();
      this.db.prepare("UPDATE friend_requests SET status = 'accepted', updated_at = ? WHERE id = ?").run(now, req.id);
      this.insertFriendshipBoth(req.from_user_id, req.to_user_id, now);
      const convId = this.ensureDirectConversation(req.from_user_id, req.to_user_id);
      return { ok: true, request: req, conversationId: convId };
    });
  }

  rejectFriendRequest(requestId, actorId) {
    const req = this.getRequestById(requestId);
    if (!req || req.status !== 'pending') return { error: 404, message: '好友申请不存在或已处理' };
    if (req.to_user_id !== actorId) return { error: 403, message: '只能处理发给自己的好友申请' };
    this.db.prepare("UPDATE friend_requests SET status = 'rejected', updated_at = ? WHERE id = ?").run(Date.now(), req.id);
    return { ok: true, request: req };
  }

  insertFriendshipBoth(a, b, now = Date.now()) {
    this.db.prepare('INSERT OR IGNORE INTO friendships (user_id, friend_id, created_at) VALUES (?, ?, ?)').run(a, b, now);
    this.db.prepare('INSERT OR IGNORE INTO friendships (user_id, friend_id, created_at) VALUES (?, ?, ?)').run(b, a, now);
  }

  removeFriendship(userId, friendId) {
    this.db.prepare('DELETE FROM friendships WHERE (user_id = ? AND friend_id = ?) OR (user_id = ? AND friend_id = ?)')
      .run(userId, friendId, friendId, userId);
  }

  // ---------- 会话（单聊 / 群聊） ----------

  directKey(a, b) {
    return [a, b].sort().join('_');
  }

  ensureDirectConversation(userA, userB) {
    const key = this.directKey(userA, userB);
    const existing = this.db.prepare('SELECT id FROM conversations WHERE direct_key = ?').get(key);
    if (existing) {
      // 防止历史数据缺成员
      this.addMember(existing.id, userA, Date.now());
      this.addMember(existing.id, userB, Date.now());
      return existing.id;
    }
    const id = randomUUID();
    const now = Date.now();
    this.db.prepare(
      "INSERT INTO conversations (id, kind, title, emoji, owner_id, direct_key, last_message_at, created_at) VALUES (?, 'dm', '', '🐾', NULL, ?, 0, ?)"
    ).run(id, key, now);
    this.addMember(id, userA, now);
    this.addMember(id, userB, now);
    return id;
  }

  createGroupConversation(ownerId, title, memberIds, emoji = '🐾') {
    const id = randomUUID();
    const now = Date.now();
    this.db.prepare(
      "INSERT INTO conversations (id, kind, title, emoji, owner_id, direct_key, last_message_at, created_at) VALUES (?, 'group', ?, ?, ?, NULL, 0, ?)"
    ).run(id, title, emoji || '🐾', ownerId, now);
    this.addMember(id, ownerId, now);
    for (const uid of memberIds) this.addMember(id, uid, now);
    return id;
  }

  addMember(conversationId, userId, now = Date.now()) {
    this.db.prepare(
      'INSERT OR IGNORE INTO conversation_members (conversation_id, user_id, joined_at, last_read_at) VALUES (?, ?, ?, ?)'
    ).run(conversationId, userId, now, now);
  }

  getConversation(conversationId) {
    return this.db.prepare('SELECT * FROM conversations WHERE id = ?').get(conversationId);
  }

  isConversationMember(conversationId, userId) {
    return Boolean(
      this.db.prepare('SELECT 1 FROM conversation_members WHERE conversation_id = ? AND user_id = ?').get(conversationId, userId)
    );
  }

  listConversationMembers(conversationId) {
    return this.db.prepare(
      `SELECT u.id, u.nickname, u.avatar_emoji FROM conversation_members m JOIN users u ON u.id = m.user_id
       WHERE m.conversation_id = ? ORDER BY m.joined_at ASC`
    ).all(conversationId);
  }

  listMemberIds(conversationId) {
    return this.db.prepare('SELECT user_id FROM conversation_members WHERE conversation_id = ?').all(conversationId).map(r => r.user_id);
  }

  listConversationsForUser(userId) {
    return this.db.prepare(
      `SELECT c.*, m.last_read_at AS my_last_read_at,
              (SELECT COUNT(*) FROM messages msg WHERE msg.conversation_id = c.id AND msg.sender_id != ? AND msg.created_at > m.last_read_at) AS unread_count
       FROM conversations c
       JOIN conversation_members m ON m.conversation_id = c.id
       WHERE m.user_id = ?
       ORDER BY CASE WHEN c.last_message_at > 0 THEN c.last_message_at ELSE c.created_at END DESC, c.created_at DESC`
    ).all(userId, userId);
  }

  getLastMessage(conversationId) {
    return this.db.prepare(
      `SELECT m.*, u.nickname AS sender_name, u.avatar_emoji AS sender_emoji
       FROM messages m JOIN users u ON u.id = m.sender_id
       WHERE m.conversation_id = ? ORDER BY m.created_at DESC, m.rowid DESC LIMIT 1`
    ).get(conversationId);
  }

  // ---------- 消息 ----------

  insertMessage(conversationId, senderId, body) {
    const id = randomUUID();
    const now = Date.now();
    return this.tx(() => {
      this.db.prepare('INSERT INTO messages (id, conversation_id, sender_id, body, created_at) VALUES (?, ?, ?, ?, ?)')
        .run(id, conversationId, senderId, body, now);
      this.db.prepare('UPDATE conversations SET last_message_at = MAX(last_message_at, ?) WHERE id = ?').run(now, conversationId);
      this.db.prepare('UPDATE conversation_members SET last_read_at = MAX(last_read_at, ?) WHERE conversation_id = ? AND user_id = ?')
        .run(now, conversationId, senderId);
      return this.getMessageById(id);
    });
  }

  getMessageById(id) {
    return this.db.prepare(
      `SELECT m.*, u.nickname AS sender_name, u.avatar_emoji AS sender_emoji
       FROM messages m JOIN users u ON u.id = m.sender_id WHERE m.id = ?`
    ).get(id);
  }

  listMessages(conversationId, before = null, limit = 50) {
    const rows = this.db.prepare(
      `SELECT m.*, u.nickname AS sender_name, u.avatar_emoji AS sender_emoji
       FROM messages m JOIN users u ON u.id = m.sender_id
       WHERE m.conversation_id = ? AND (? IS NULL OR m.created_at < ?)
       ORDER BY m.created_at DESC, m.rowid DESC LIMIT ?`
    ).all(conversationId, before, before, limit);
    return rows.reverse();
  }

  markConversationRead(conversationId, userId) {
    const now = Date.now();
    this.db.prepare(
      'UPDATE conversation_members SET last_read_at = MAX(last_read_at, ?) WHERE conversation_id = ? AND user_id = ?'
    ).run(now, conversationId, userId);
    return now;
  }

  // ---------- 序列化 ----------

  publicUser(row) {
    if (!row) return null;
    return {
      id: row.id,
      nickname: row.nickname,
      avatarEmoji: row.avatar_emoji,
      createdAt: row.created_at,
    };
  }

  selfUser(row) {
    if (!row) return null;
    return {
      ...this.publicUser(row),
      email: row.email,
    };
  }

  friendUser(row) {
    return {
      ...this.publicUser(row),
      email: row.email || undefined,
      friendshipCreatedAt: row.friendship_created_at,
    };
  }

  serializeMessage(row) {
    return {
      id: row.id,
      conversationId: row.conversation_id,
      senderId: row.sender_id,
      senderName: row.sender_name,
      senderEmoji: row.sender_emoji,
      body: row.body,
      createdAt: row.created_at,
    };
  }

  serializeConversation(row, viewerId) {
    const memberRows = this.listConversationMembers(row.id);
    let peer = null;
    let title = row.title;
    let emoji = row.emoji;
    if (row.kind === 'dm') {
      const other = memberRows.find(m => m.id !== viewerId) || memberRows[0];
      if (other) {
        peer = { id: other.id, nickname: other.nickname, avatarEmoji: other.avatar_emoji };
        title = other.nickname;
        emoji = other.avatar_emoji;
      }
    }
    const last = this.getLastMessage(row.id);
    return {
      id: row.id,
      kind: row.kind,
      title,
      emoji,
      ownerId: row.owner_id,
      peer,
      memberCount: memberRows.length,
      members: memberRows.map(m => ({ id: m.id, nickname: m.nickname, avatarEmoji: m.avatar_emoji })),
      unreadCount: row.unread_count ?? 0,
      lastMessage: last ? this.serializeMessage(last) : null,
      createdAt: row.created_at,
      lastMessageAt: row.last_message_at,
    };
  }

  conversationSummaryFor(conversationId, viewerId) {
    const row = this.db.prepare(
      `SELECT c.*, m.last_read_at AS my_last_read_at,
              (SELECT COUNT(*) FROM messages msg WHERE msg.conversation_id = c.id AND msg.sender_id != ? AND msg.created_at > m.last_read_at) AS unread_count
       FROM conversations c JOIN conversation_members m ON m.conversation_id = c.id
       WHERE c.id = ? AND m.user_id = ?`
    ).get(viewerId, conversationId, viewerId);
    return row ? this.serializeConversation(row, viewerId) : null;
  }
}
