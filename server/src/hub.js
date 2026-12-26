import { WebSocketServer, WebSocket } from 'ws';

export class RealtimeHub {
  constructor(store) {
    this.store = store;
    this.wss = new WebSocketServer({ noServer: true, maxPayload: 64 * 1024 });
    this.clients = new Map(); // userId -> Set<WebSocket>

    this.wss.on('connection', (ws, user) => {
      ws.userId = user.id;
      ws.isAlive = true;
      if (!this.clients.has(user.id)) this.clients.set(user.id, new Set());
      this.clients.get(user.id).add(ws);

      ws.on('pong', () => { ws.isAlive = true; });
      ws.on('message', (raw) => {
        let msg;
        try { msg = JSON.parse(raw.toString()); } catch { return; }
        if (msg && msg.type === 'ping') {
          this.sendRaw(ws, { type: 'pong', serverTime: Date.now() });
        }
      });
      ws.on('close', () => {
        const set = this.clients.get(user.id);
        if (set) {
          set.delete(ws);
          if (set.size === 0) this.clients.delete(user.id);
        }
      });

      this.sendRaw(ws, { type: 'ready', userId: user.id, serverTime: Date.now() });
    });

    this.heartbeat = setInterval(() => {
      for (const ws of this.wss.clients) {
        if (!ws.isAlive) {
          ws.terminate();
          continue;
        }
        ws.isAlive = false;
        ws.ping();
      }
    }, 30_000);
    this.heartbeat.unref?.();
  }

  handleUpgrade(req, socket, head) {
    const url = new URL(req.url, 'http://localhost');
    if (url.pathname !== '/ws') {
      socket.destroy();
      return;
    }
    const authHeader = req.headers.authorization || '';
    const bearer = authHeader.startsWith('Bearer ') ? authHeader.slice(7).trim() : '';
    const token = bearer || url.searchParams.get('token') || '';
    const user = this.store.getSessionUser(token);
    if (!user) {
      socket.write('HTTP/1.1 401 Unauthorized\r\nConnection: close\r\n\r\n');
      socket.destroy();
      return;
    }
    this.wss.handleUpgrade(req, socket, head, (ws) => {
      this.wss.emit('connection', ws, user);
    });
  }

  sendRaw(ws, payload) {
    if (ws.readyState === WebSocket.OPEN) {
      ws.send(JSON.stringify(payload));
      return true;
    }
    return false;
  }

  sendToUser(userId, payload) {
    const set = this.clients.get(userId);
    if (!set) return 0;
    let count = 0;
    for (const ws of set) {
      if (this.sendRaw(ws, payload)) count++;
    }
    return count;
  }

  sendToUsers(userIds, payload) {
    const unique = new Set(userIds);
    let count = 0;
    for (const uid of unique) count += this.sendToUser(uid, payload);
    return count;
  }

  isOnline(userId) {
    return (this.clients.get(userId)?.size || 0) > 0;
  }

  close() {
    clearInterval(this.heartbeat);
    for (const ws of this.wss.clients) ws.terminate();
    this.wss.close();
  }
}
