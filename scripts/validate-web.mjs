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

// 6. 「我和狗狗」照片足迹：合成 JPEG/EXIF 解析测试
assert.match(html, /id="footprint-view"/, 'index.html 应包含 #footprint-view 容器');
assert.ok(html.indexOf('js/footprints.js') > html.indexOf('js/app.js'), 'footprints.js 应在 app.js 之后加载');

const footprintsContext = {
  window: {},
  localStorage: { getItem: () => null, setItem: () => {} },
};
vm.runInNewContext(read('pawpal/js/footprints.js'), footprintsContext);
const exif = footprintsContext.window.SummerEXIF;
assert.ok(exif && typeof exif.parseJpegExif === 'function', 'footprints.js 应导出 SummerEXIF.parseJpegExif');

function buildExifJpeg({ little = true, latRef = 'N', lat = [31, 11, 6], lonRef = 'E', lon = [121, 27, 43], date = '2026:05:06 17:30:00', withGps = true } = {}) {
  const tiff = new Uint8Array(192);
  const view = new DataView(tiff.buffer);
  const u16 = (p, v) => view.setUint16(p, v, little);
  const u32 = (p, v) => view.setUint32(p, v, little);
  tiff[0] = little ? 0x49 : 0x4D;
  tiff[1] = little ? 0x49 : 0x4D;
  u16(2, 42);
  u32(4, 8);

  u16(8, withGps ? 2 : 1);
  const ifd0Entry = (i, tag, type, count, value) => {
    const p = 10 + i * 12;
    u16(p, tag); u16(p + 2, type); u32(p + 4, count); u32(p + 8, value);
  };
  ifd0Entry(0, 0x8769, 4, 1, 38);
  if (withGps) ifd0Entry(1, 0x8825, 4, 1, 56);
  u32(34, 0);

  u16(38, 1);
  u16(40, 0x9003); u16(42, 2); u32(44, 20); u32(48, 112);
  u32(52, 0);

  u16(56, 4);
  const gpsEntry = (i, tag, type, count, value) => {
    const p = 58 + i * 12;
    u16(p, tag); u16(p + 2, type); u32(p + 4, count); u32(p + 8, value);
  };
  gpsEntry(0, 1, 2, 2, 0);
  tiff[66] = latRef.charCodeAt(0);
  gpsEntry(1, 2, 5, 3, 136);
  gpsEntry(2, 3, 2, 2, 0);
  tiff[90] = lonRef.charCodeAt(0);
  gpsEntry(3, 4, 5, 3, 160);
  u32(106, 0);

  for (const [base, parts] of [[136, lat], [160, lon]]) {
    parts.forEach((v, i) => { u32(base + i * 8, v); u32(base + i * 8 + 4, 1); });
  }
  for (let i = 0; i < date.length; i += 1) tiff[112 + i] = date.charCodeAt(i);
  tiff[112 + date.length] = 0;

  const tiffLength = 192;
  const segLength = 2 + 6 + tiffLength;
  const jpeg = new Uint8Array(2 + 2 + segLength + 2);
  jpeg[0] = 0xFF; jpeg[1] = 0xD8;
  jpeg[2] = 0xFF; jpeg[3] = 0xE1;
  jpeg[4] = (segLength >> 8) & 0xFF; jpeg[5] = segLength & 0xFF;
  jpeg.set([0x45, 0x78, 0x69, 0x66, 0, 0], 6);
  jpeg.set(tiff, 12);
  jpeg[jpeg.length - 2] = 0xFF; jpeg[jpeg.length - 1] = 0xD9;
  return jpeg;
}

const le = exif.parseJpegExif(buildExifJpeg());
assert.ok(le && Math.abs(le.latitude - 31.185) < 1e-9 && Math.abs(le.longitude - 121.46194444444444) < 1e-9, `小端经纬度解析错误: ${JSON.stringify(le)}`);
assert.equal(le.timestamp, new Date(2026, 4, 6, 17, 30, 0).getTime(), 'EXIF DateTimeOriginal 时间解析错误');

const be = exif.parseJpegExif(buildExifJpeg({ little: false, latRef: 'S', lat: [33, 52, 0], lonRef: 'W', lon: [151, 12, 30] }));
assert.ok(be && Math.abs(be.latitude - (-33.86666666666667)) < 1e-9 && Math.abs(be.longitude - (-151.20833333333334)) < 1e-9, `大端南纬西经符号错误: ${JSON.stringify(be)}`);

const noGps = exif.parseJpegExif(buildExifJpeg({ withGps: false }));
assert.ok(noGps && noGps.latitude === null && noGps.longitude === null, '无 GPS 信息时应返回 null 经纬度而非伪造坐标');

const invalidDate = exif.parseJpegExif(buildExifJpeg({ date: '2026:02:31 10:00:00' }));
assert.equal(invalidDate.timestamp, null, '非法日期 2026:02:31 必须拒绝');

const zeroCoord = exif.parseJpegExif(buildExifJpeg({ lat: [0, 0, 0], lon: [0, 0, 0] }));
assert.equal(zeroCoord.latitude, null, '0,0 无效坐标应拒绝');
assert.equal(exif.parseJpegExif(new Uint8Array([0x89, 0x50, 0x4E, 0x47])), null, '非 JPEG 数据应返回 null');
assert.equal(exif.parseJpegExif(buildExifJpeg().slice(0, 20)), null, '截断 APP1 段应安全返回 null');
assert.equal(exif.parseExifDate('2026:13:01 00:00:00'), null, '非法月份必须拒绝');

// 轻量 DOM 冒烟测试：示例载入、手动补点、隐私模糊渲染、本地存储
const fakeStorage = {};
const fakeEls = {
  'footprint-view': { innerHTML: '', classList: { add() {}, remove() {} } },
  'fp-man-place': { value: '测试宠物草坪' },
  'fp-man-lat': { value: '31.186' },
  'fp-man-lon': { value: '121.466' },
  'fp-man-date': { value: '2026-05-06T17:30' },
  'fp-man-dog': { value: 'd2' },
  'fp-man-vis': { value: 'public' },
};
const domSandbox = {
  window: { confirm: () => true, open() {} },
  document: { getElementById: (id) => fakeEls[id] || null },
  localStorage: { getItem: (k) => fakeStorage[k] ?? null, setItem: (k, v) => { fakeStorage[k] = v; } },
  MY_DOGS: [{ id: 'd1', name: '豆包' }, { id: 'd2', name: '麻糬' }],
  toast() {},
  alert() {},
  setTimeout() {},
  CSS: { escape: (s) => s },
};
vm.runInNewContext(read('pawpal/js/footprints.js'), domSandbox);
const fpUI = domSandbox.window;
assert.equal(fpUI.footprintSummaryText(), '照片足迹');
fpUI.loadSampleFootprints();
assert.equal(fpUI.footprintSummaryText(), '3 处', '示例足迹载入后摘要应显示 3 处');
assert.ok(fakeEls['footprint-view'].innerHTML.includes('徐汇滨江'), '足迹页渲染示例卡片失败');
fpUI.toggleFootprintManual();
assert.ok(fakeEls['footprint-view'].innerHTML.includes('手动添加足迹'), '手动补点弹窗未渲染');
fpUI.saveManualFootprint();
assert.equal(fpUI.footprintSummaryText(), '4 处', '手动补点后足迹数量应增加');
fpUI.setFootprintVisFilter('public');
const publicHtml = fakeEls['footprint-view'].innerHTML;
assert.ok(publicHtml.includes('31.19, 121.47') && !publicHtml.includes('31.186'), '公开足迹展示坐标必须模糊到 0.01 精度');
const persisted = JSON.parse(fakeStorage.summer_footprints_v1);
assert.equal(persisted.length, 4, '足迹变更应持久化到 localStorage');

console.log('✔ Web 资源引用、manifest、种子数据结构与交叉引用检查通过');
console.log(`✔ 已校验 ${data.WALKS.length} 个活动、${data.PLACES.length} 个场所、${data.FRIENDS.length} 位狗友、${data.DAILY_QUEST_POOL.length} 个每日任务模板`);
console.log('✔ 任务状态、日期种子确定性抽取与等级阈值测试通过');
console.log('✔ 照片足迹入口、EXIF 大小端/GPS 方向/时间解析及异常输入测试通过');
