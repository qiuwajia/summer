# Summer 实时社交聊天后端（`server/`）

为 iOS 原生版提供真实的多人社交与聊天能力：**邮箱 + 密码注册登录、好友申请/同意、单聊（DM）、群聊、历史消息、未读数与 WebSocket 实时推送**。

## 成本与技术选型

- **运行成本 ¥0（自建）**：不依赖 Firebase、Supabase 或第三方推送/IM 配额。
- **运行时**：Node.js **22.5+**（使用内置 `node:sqlite`，无需编译原生 SQLite 模块）。
- **唯一第三方依赖**：[`ws@8.23.4`](https://www.npmjs.com/package/ws)（WebSocket 服务端）。
- **持久化**：SQLite（WAL 模式，外键开启），默认文件 `server/data/summer.sqlite`（已 gitignore）。

## 本地启动（局域网两台手机互通）

环境要求：Node.js ≥ 22.5（macOS 若使用 WorkBuddy 内置 Node 22 亦可）。

```bash
# 在仓库根目录一键启动（自动 npm ci 并监听 0.0.0.0:8787）
bash scripts/start-summer-server.sh

# 或直接：
cd server
npm ci
npm start
```

启动后终端会打印所有网卡的局域网地址，例如：

```text
[Summer] 实时聊天服务已启动（SQLite: .../server/data/summer.sqlite）
  本机访问:   http://127.0.0.1:8787/
  局域网访问: http://192.168.50.91:8787/  (真机可用，网卡 en0)
  WebSocket:  ws://<上述地址>/ws
```

可配置环境变量：

| 变量 | 默认值 | 说明 |
|---|---|---|
| `PORT` | `8787` | HTTP / WebSocket 监听端口 |
| `HOST` | `0.0.0.0` | 监听地址（局域网真机访问必须保持 `0.0.0.0`） |
| `DB_PATH` | `server/data/summer.sqlite` | SQLite 数据库文件路径（测试时可用 `:memory:`） |

## 客户端怎么填服务器地址

在 iOS App「消息」Tab：
- 未登录时点击右上角「服务器设置」；登录后点齿轮图标（`cloud-hub-settings-btn`）。
- **模拟器**：默认 `http://127.0.0.1:8787`（模拟器与 Mac 共享网络命名空间，直接访问 Mac 本机后端）。
- **真机（与 Mac 同一 Wi-Fi）**：默认取开发机当前局域网 IP（如 `http://192.168.50.91:8787`）；若 Mac 换网络后 IP 变化，手动填 `http://<新IP>:8787` 保存即可，无需重新编译。
- 真机首次访问局域网 IP 时，iOS 会弹出「允许 Summer 查找并连接到本地网络中的设备吗？」，请点**允许**。`Info.plist` 已配置 `NSAllowsLocalNetworking` 与明文 HTTP 例外。

> 如果 Mac 开了 TUN / fake-IP 代理工具，局域网直连不受影响；若真机开着全局代理 App，访问 `192.168.x.x` 时请确认代理已放行局域网直连。

## 网页测试台

浏览器打开 `http://127.0.0.1:8787/`（或局域网地址），会加载 `server/public/index.html`：
- 注册两个账号（也可一个浏览器登录、一台手机 App 登录另一个账号）。
- 支持搜索昵称/邮箱加好友、处理好友申请、发起私聊、勾选好友建群、实时收发消息与未读角标。
- Mac 网页端可以作为“第三台设备”直接和两台手机实时互聊。

## 公网部署（异地两台手机不在同一 Wi-Fi）

局域网内免费互通；异地使用需要把 `server/` 部署到一台有公网 IP 的服务器上（例如轻量应用服务器，常见 ¥30–99/年促销款即可跑，1 核 1G/2G 足够）：

1. 把仓库拉到服务器，安装 Node 22+，执行 `cd server && npm ci --omit=dev`。
2. 用进程守护运行（示例）：
   ```bash
   pm2 start src/index.js --name summer-chat --node-args="--disable-warning=ExperimentalWarning"
   pm2 save
   ```
   生产环境建议显式设置 `DB_PATH=/var/lib/summer/summer.sqlite` 指向持久化磁盘目录。
3. **异地强烈建议配域名 + HTTPS/WSS**（纯 `http://` 公网明文会被运营商或 iOS ATS 限制，且密码与 token 不应明文过公网）。用 Nginx / Caddy 反向代理到 `127.0.0.1:8787`，必须放行 WebSocket Upgrade 头：
   ```nginx
   location / {
       proxy_pass http://127.0.0.1:8787;
       proxy_http_version 1.1;
       proxy_set_header Upgrade $http_upgrade;
       proxy_set_header Connection "upgrade";
       proxy_set_header Host $host;
       proxy_set_header X-Forwarded-Proto $scheme;
       proxy_read_timeout 3600s;
   }
   ```
4. 在 App「聊天服务器设置」里填入 `https://chat.example.com`（客户端会自动把 WebSocket 映射为 `wss://.../ws`）。

## API 与 WebSocket 协议概览

除 WebSocket 握手外，所有写操作均走 HTTP REST，使用 `Authorization: Bearer <token>`。响应中的用户 ID 为 UUID 字符串，时间戳统一为 Unix 毫秒（`Int64`）。

| 方法 | 路径 | 说明 |
|---|---|---|
| `POST` | `/api/v1/auth/register` | 邮箱 + 密码（6–128 位）+ 昵称（可选 `avatarEmoji`）注册，返回 `{ token, user }` |
| `POST` | `/api/v1/auth/login` | 登录（邮箱不区分大小写），返回 `{ token, user }` |
| `POST` | `/api/v1/auth/logout` | 注销当前 token |
| `GET` | `/api/v1/me` | 当前用户资料 |
| `GET` | `/api/v1/users/search?q=` | 按昵称或邮箱前缀搜索用户（排除自己） |
| `GET` | `/api/v1/friends` | 我的好友列表 |
| `GET` | `/api/v1/friend-requests` | `{ incoming, outgoing }` 收到/发出的待处理申请 |
| `POST` | `/api/v1/friend-requests` | 发送申请 `{ userId }`；若对方已向我发过申请则自动互加并建 DM |
| `POST` | `/api/v1/friend-requests/:id/accept` | 同意申请，自动建立单聊会话并返回 `conversationId` |
| `POST` | `/api/v1/friend-requests/:id/reject` | 拒绝申请 |
| `GET` | `/api/v1/conversations` | 我的会话列表（含 `lastMessage` 发送者昵称/头像、`unreadCount`） |
| `POST` | `/api/v1/conversations/dm` | 与好友打开/创建单聊 `{ userId }`（非好友返回 403） |
| `POST` | `/api/v1/conversations/group` | 建群 `{ title, memberIds }`（成员必须来自自己的好友） |
| `GET` | `/api/v1/conversations/:id/messages?limit=` | 拉取历史消息（非成员 403） |
| `POST` | `/api/v1/conversations/:id/messages` | 发送文本消息 `{ body }`（1–2000 字，非成员 403） |
| `POST` | `/api/v1/conversations/:id/read` | 标记会话已读（清零自己的未读计数） |

### WebSocket `/ws`

- 连接地址：`ws://<host>:8787/ws?token=<token>`（也支持 `Authorization: Bearer` 请求头）。
- 握手失败（token 无效）直接关闭连接；认证成功先下发 `{"type":"ready",...}`。
- 同一账号支持**多台设备同时在线**，服务端向该用户的所有在线连接广播。
- 客户端每 20s 发 `{"type":"ping"}` 保活，服务端回 `{"type":"pong"}`。
- 服务端推送事件类型：
  - `new_message`：`{ type, message: { id, conversationId, senderId, senderName, senderEmoji, body, createdAt } }`（自己发送的消息也会通过 WS 回声一次，客户端按 `id` 去重合并）。
  - `friend_request`：收到新好友申请。
  - `friend_request_update`：好友申请列表变化。
  - `friend_accepted`：对方同意了我的申请（携带对方资料与 `conversationId`）。
  - `conversation_added`：被拉入新群聊或新建了单聊会话，客户端收到后刷新会话列表。

## 测试

```bash
# 后端 API + WebSocket 集成测试（认证/哈希、好友与单聊多设备实时、群聊越权隔离、重启持久化）
cd server && npm test

# iOS 云端模型 / 事件解析 / 去重合并测试（macOS，无需模拟器）
bash scripts/test-ios-cloud.sh

# 端到端实时聊天 UI 测试（macOS + 模拟器）：
# Mac 端启动独立测试后端与 Bob 真实 WS 编排器，XCUITest 只做纯 UI 操作并截图。
bash scripts/test-ios-cloud-ui.sh <模拟器UDID>
```
