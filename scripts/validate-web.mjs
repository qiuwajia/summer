#!/usr/bin/env node
/**
 * Web 版数据、资源与核心任务逻辑校验。
 * 不引入第三方依赖，可在 Node 22+ 和 GitHub Actions 中直接运行。
 */
import assert from 'node:assert/strict';
import fs from 'node:fs';
import path from 'node:path';
import vm from 'node:vm';
import { fileURLToPath } from 'node:url';

const root = path.resolve(path.dirname(fileURLToPath(import.meta.url)), '..');
const webDir = path.join(root, 'pawpal');
const read = (rel) => fs.readFileSync(path.join(root, rel), 'utf8');
const existsWeb = (rel) => fs.existsSync(path.join(webDir, rel));

const dataCode = read('pawpal/js/data.js');
const appCode = read('pawpal/js/app.js');
const html = read('pawpal/index.html');

// 1. 基础品牌与 HTML 本地资源引用
assert.match(html, /<title>Summer[^<]*<\/title>/, 'HTML title 应以 Summer 品牌开头');
assert.match(html, /name="apple-mobile-web-app-title" content="Summer"/, 'iOS Web App 标题应为 Summer');
const refs = [...html.matchAll(/(?:src|href)="([^"]+)"/g)].map((m) => m[1]);
for (const ref of refs) {
  if (/^(https?:|data:|#)/.test(ref)) continue;
  assert.ok(existsWeb(ref), `HTML 引用的资源不存在: ${ref}`);
}

// 2. manifest.json 合法性
const manifest = JSON.parse(read('pawpal/manifest.json'));
assert.equal(manifest.name, 'Summer');
assert.equal(manifest.short_name, 'Summer');
assert.equal(manifest.lang, 'zh-CN');
for (const icon of manifest.icons || []) {
  assert.ok(existsWeb(icon.src), `manifest 图标不存在: ${icon.src}`);
}

// 3. 在隔离 VM 中加载种子数据与纯函数，验证数据完整性与确定性逻辑
function extractFunction(source, name) {
  const start = source.indexOf(`function ${name}(`);
  assert.notEqual(start, -1, `找不到函数: ${name}`);
  const braceStart = source.indexOf('{', start);
  let depth = 0;
  for (let i = braceStart; i < source.length; i += 1) {
    if (source[i] === '{') depth += 1;
    if (source[i] === '}') {
      depth -= 1;
      if (depth === 0) return source.slice(start, i + 1);
    }
  }
  throw new Error(`函数大括号未闭合: ${name}`);
}

const pureFunctions = ['dayKey', 'freshQuestState', 'seededPick', 'getLevel']
  .map((name) => extractFunction(appCode, name))
  .join('\n\n');

const context = {};
vm.runInNewContext(
  `${dataCode}\n${pureFunctions}\n` +
    `this.__data = JSON.parse(JSON.stringify({ MY_DOGS, FRIENDS, PLACES, WALKS, CHATS, ONBOARD_QUESTS, DAILY_QUEST_POOL, LEVELS, BADGES }));\n` +
    `this.__fns = { dayKey, freshQuestState, seededPick, getLevel };`,
  context
);
const data = context.__data;
const fns = context.__fns;

// 4. 种子数据结构、ID 唯一性与交叉引用
for (const key of ['MY_DOGS', 'FRIENDS', 'PLACES', 'WALKS', 'CHATS', 'ONBOARD_QUESTS', 'DAILY_QUEST_POOL', 'BADGES']) {
  assert.ok(Array.isArray(data[key]) && data[key].length > 0, `${key} 应为非空数组`);
  const ids = data[key].map((x) => x.id);
  assert.ok(ids.every(Boolean), `${key} 每项都必须有 id`);
  assert.equal(new Set(ids).size, ids.length, `${key} 存在重复 id`);
}
assert.ok(Array.isArray(data.LEVELS) && data.LEVELS.length > 0, 'LEVELS 应为非空数组');
assert.equal(new Set(data.LEVELS.map((l) => l.lv)).size, data.LEVELS.length, 'LEVELS 的 lv 不得重复');

const friendIds = new Set(data.FRIENDS.map((f) => f.id));
for (const walk of data.WALKS) {
  assert.ok(walk.title && walk.place && walk.time, `活动 ${walk.id} 缺少标题/地点/时间`);
  assert.ok(Number.isInteger(walk.people) && Number.isInteger(walk.max) && walk.max > 0 && walk.max >= walk.people, `活动 ${walk.id} 人数配置非法`);
  assert.ok(Array.isArray(walk.joined), `活动 ${walk.id} joined 应为数组`);
  for (const id of walk.joined) assert.ok(friendIds.has(id), `活动 ${walk.id} 引用了不存在的狗友: ${id}`);
  for (const asset of [walk.dogAvatar, walk.hostAvatar]) {
    if (typeof asset === 'string' && asset.startsWith('assets/')) {
      assert.ok(existsWeb(asset), `活动头像资源不存在: ${asset}`);
    }
  }
}
for (const dog of data.MY_DOGS) {
  if (typeof dog.avatar === 'string' && dog.avatar.startsWith('assets/')) {
    assert.ok(existsWeb(dog.avatar), `狗狗头像资源不存在: ${dog.avatar}`);
  }
}

const validGoto = new Set(['discover', 'map', 'post', 'messages', 'profile', 'quest']);
for (const quest of [...data.ONBOARD_QUESTS, ...data.DAILY_QUEST_POOL]) {
  assert.ok(Number.isInteger(quest.point) && quest.point > 0, `任务 ${quest.id} 积分必须为正整数`);
  assert.ok(Number.isInteger(quest.target) && quest.target > 0, `任务 ${quest.id} 目标必须为正整数`);
  assert.ok(quest.event && quest.title && quest.desc, `任务 ${quest.id} 缺少文案或事件名`);
  assert.ok(validGoto.has(quest.goto), `任务 ${quest.id} goto 非法: ${quest.goto}`);
}
for (let i = 1; i < data.LEVELS.length; i += 1) {
  assert.ok(data.LEVELS[i].min > data.LEVELS[i - 1].min, '等级经验门槛必须严格递增');
}

// 5. 核心纯函数测试：日期键、初始状态、种子抽取确定性、等级阈值
assert.equal(fns.dayKey(new Date('2026-05-06T12:00:00')), '2026-05-06');
const fresh = fns.freshQuestState();
assert.equal(fresh.xp, 0);
assert.equal(fresh.streak, 0);
assert.deepEqual(Array.from(fresh.badges), []);
assert.ok(Array.isArray(fresh.badges) && fresh.badges.length === 0, '新任务状态 badges 应为空数组');

const pool = data.DAILY_QUEST_POOL;
for (const seed of ['2026-11-18', '2026-11-19', '2026-12-25']) {
  const pick1 = Array.from(fns.seededPick(seed, pool, 3));
  const pick2 = Array.from(fns.seededPick(seed, pool, 3));
  assert.deepEqual(pick1, pick2, `同一日期种子结果必须一致: ${seed}`);
  assert.equal(pick1.length, 3, '每日任务应抽满 3 个');
  assert.equal(new Set(pick1).size, 3, '每日任务抽取不应重复');
  const validIds = new Set(pool.map((q) => q.id));
  assert.ok(pick1.every((id) => validIds.has(id)), '抽出的任务必须来自每日任务池');
}

assert.equal(fns.getLevel(0).cur.lv, 1);
assert.equal(fns.getLevel(79).cur.lv, 1);
assert.equal(fns.getLevel(80).cur.lv, 2);
assert.equal(fns.getLevel(600).cur.lv, 5);
assert.equal(fns.getLevel(600).next, null);

console.log('✔ Web 资源引用、manifest、种子数据结构与交叉引用检查通过');
console.log(`✔ 已校验 ${data.WALKS.length} 个活动、${data.PLACES.length} 个场所、${data.FRIENDS.length} 位狗友、${data.DAILY_QUEST_POOL.length} 个每日任务模板`);
console.log('✔ 任务状态、日期种子确定性抽取与等级阈值测试通过');
