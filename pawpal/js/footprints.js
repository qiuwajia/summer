/* ============================================================
   Summer — 「我和狗狗」照片地理足迹
   原图与 EXIF 仅在本地处理；localStorage 只保存压缩缩略图与元数据。
   ============================================================ */
(function(){
  'use strict';

  // ---------- 纯函数：JPEG APP1 / TIFF EXIF 解析 ----------
  function readU16(bytes, pos, little){
    if(pos < 0 || pos + 2 > bytes.length) return null;
    return little ? (bytes[pos] | (bytes[pos+1] << 8)) : ((bytes[pos] << 8) | bytes[pos+1]);
  }
  function readU32(bytes, pos, little){
    if(pos < 0 || pos + 4 > bytes.length) return null;
    const v = little
      ? (bytes[pos] | (bytes[pos+1] << 8) | (bytes[pos+2] << 16) | (bytes[pos+3] << 24)) >>> 0
      : ((bytes[pos] << 24) | (bytes[pos+1] << 16) | (bytes[pos+2] << 8) | bytes[pos+3]) >>> 0;
    return v;
  }
  function readASCII(bytes, pos, count){
    if(pos < 0 || count < 0 || pos + count > bytes.length) return '';
    let out = '';
    for(let i=0;i<count;i++){
      const c = bytes[pos+i];
      if(c === 0) break;
      out += String.fromCharCode(c);
    }
    return out.trim();
  }
  function readRational(bytes, pos, little){
    const n = readU32(bytes, pos, little);
    const d = readU32(bytes, pos + 4, little);
    if(n === null || d === null || d === 0) return null;
    return n / d;
  }
  function parseExifDate(value){
    const m = /^(\d{4}):(\d{2}):(\d{2})\s+(\d{2}):(\d{2}):(\d{2})/.exec(value || '');
    if(!m) return null;
    const [ , ys, mos, ds, hs, mins, ss ] = m;
    const y = Number(ys), mo = Number(mos), d = Number(ds), h = Number(hs), mi = Number(mins), s = Number(ss);
    const dt = new Date(y, mo - 1, d, h, mi, s);
    if(dt.getFullYear() !== y || dt.getMonth() !== mo - 1 || dt.getDate() !== d || dt.getHours() !== h || dt.getMinutes() !== mi || dt.getSeconds() !== s) return null;
    return dt.getTime();
  }
  function parseTIFF(bytes, tiffStart, tiffEnd){
    try{
      if(tiffStart + 8 > tiffEnd) return null;
      const order = (bytes[tiffStart] << 8) | bytes[tiffStart+1];
      const little = order === 0x4949;
      if(!little && order !== 0x4D4D) return null;
      if(readU16(bytes, tiffStart + 2, little) !== 42) return null;

      function entries(ifdOffset){
        const base = tiffStart + ifdOffset;
        if(base < tiffStart || base + 2 > tiffEnd) return [];
        const count = readU16(bytes, base, little);
        if(count === null) return [];
        const map = {};
        for(let i=0;i<count;i++){
          const entry = base + 2 + i * 12;
          if(entry + 12 > tiffEnd) break;
          const tag = readU16(bytes, entry, little);
          const type = readU16(bytes, entry + 2, little);
          const n = readU32(bytes, entry + 4, little);
          map[tag] = { entry, type, count: n };
        }
        return map;
      }
      function dataPos(info){
        const sizes = {1:1, 2:1, 3:2, 4:4, 5:8, 7:1, 10:8};
        const size = sizes[info.type] || 1;
        if(info.count * size <= 4) return info.entry + 8;
        const rel = readU32(bytes, info.entry + 8, little);
        return rel === null ? -1 : tiffStart + rel;
      }
      function stringTag(info){
        if(!info) return '';
        return readASCII(bytes, dataPos(info), Math.min(info.count, 64));
      }
      function rationalArray(info){
        if(!info) return [];
        const pos = dataPos(info);
        const arr = [];
        for(let i=0;i<Math.min(info.count, 4);i++){
          const v = readRational(bytes, pos + i * 8, little);
          if(v === null) return [];
          arr.push(v);
        }
        return arr;
      }

      const ifd0 = entries(readU32(bytes, tiffStart + 4, little) || 0);
      const exif = ifd0[0x8769] ? entries(readU32(bytes, dataPos(ifd0[0x8769]), little) || 0) : {};
      const gps = ifd0[0x8825] ? entries(readU32(bytes, dataPos(ifd0[0x8825]), little) || 0) : {};

      let latitude = null, longitude = null;
      const latParts = rationalArray(gps[2]);
      const lonParts = rationalArray(gps[4]);
      if(latParts.length === 3){
        latitude = latParts[0] + latParts[1] / 60 + latParts[2] / 3600;
        if(stringTag(gps[1]).toUpperCase() === 'S') latitude = -latitude;
      }
      if(lonParts.length === 3){
        longitude = lonParts[0] + lonParts[1] / 60 + lonParts[2] / 3600;
        if(stringTag(gps[3]).toUpperCase() === 'W') longitude = -longitude;
      }
      if(latitude !== null && (latitude < -90 || latitude > 90)) latitude = null;
      if(longitude !== null && (longitude < -180 || longitude > 180)) longitude = null;
      if(latitude === null || longitude === null || (latitude === 0 && longitude === 0)) { latitude = null; longitude = null; }

      const ts = parseExifDate(stringTag(exif[0x9003]) || stringTag(exif[0x9004]) || stringTag(ifd0[0x0132]));
      return { latitude, longitude, timestamp: ts };
    }catch(e){
      return null;
    }
  }
  function parseJpegExif(input){
    try{
      const bytes = input instanceof Uint8Array ? input : new Uint8Array(input);
      if(bytes.length < 4 || bytes[0] !== 0xFF || bytes[1] !== 0xD8) return null;
      let offset = 2;
      while(offset + 4 <= bytes.length){
        if(bytes[offset] !== 0xFF){ offset++; continue; }
        while(offset < bytes.length && bytes[offset] === 0xFF) offset++;
        const marker = bytes[offset++];
        if(marker === 0xDA || marker === 0xD9) break;
        if(marker === 0x01 || (marker >= 0xD0 && marker <= 0xD7)) continue;
        if(offset + 2 > bytes.length) return null;
        const segLen = (bytes[offset] << 8) | bytes[offset + 1];
        if(segLen < 2) return null;
        const segStart = offset + 2, segEnd = offset + segLen;
        if(segEnd > bytes.length) return null;
        if(marker === 0xE1 && segLen >= 8 &&
           bytes[segStart] === 0x45 && bytes[segStart+1] === 0x78 && bytes[segStart+2] === 0x69 &&
           bytes[segStart+3] === 0x66 && bytes[segStart+4] === 0 && bytes[segStart+5] === 0){
          return parseTIFF(bytes, segStart + 6, segEnd);
        }
        offset = segEnd;
      }
      return null;
    }catch(e){ return null; }
  }

  // ---------- 本地状态 ----------
  const STORE_KEY = 'summer_footprints_v1';
  const PRESETS = [
    { name:'徐汇滨江狗狗乐园', lat:31.1850, lon:121.4620 },
    { name:'世纪公园宠物草坪', lat:31.2300, lon:121.5600 },
    { name:'愚园路宠物友好咖啡', lat:31.2180, lon:121.4250 },
    { name:'共青森林公园', lat:31.2750, lon:121.5200 },
  ];
  const VIS_LABEL = { private:'仅自己', friends:'好友可见', public:'同城公开·模糊' };
  let items = loadItems();
  let filterDog = 'all';
  let filterVis = 'all';
  let importDog = 'd1';
  let defaultVis = 'private';
  let selectedId = null;
  let showManual = false;
  let busy = false;

  function loadItems(){
    try{
      const parsed = JSON.parse(localStorage.getItem(STORE_KEY) || '[]');
      return Array.isArray(parsed) ? parsed.filter(x => x && x.id && Number.isFinite(x.lat) && Number.isFinite(x.lon)) : [];
    }catch(e){ return []; }
  }
  function saveItems(){
    try{
      localStorage.setItem(STORE_KEY, JSON.stringify(items));
      return true;
    }catch(e){
      // 存储空间不足时保留位置元数据，移除最旧缩略图后重试一次。
      try{
        items.slice().reverse().slice(0, Math.max(4, Math.ceil(items.length / 2))).forEach(x => { x.thumb = ''; });
        localStorage.setItem(STORE_KEY, JSON.stringify(items));
      }catch(e2){ return false; }
      return true;
    }
  }
  function esc(s){
    return String(s == null ? '' : s).replace(/[&<>"']/g, c => ({'&':'&amp;','<':'&lt;','>':'&gt;','"':'&quot;',"'":'&#39;'}[c]));
  }
  function dogs(){ return typeof MY_DOGS !== 'undefined' ? MY_DOGS : []; }
  function dogInfo(id){ return dogs().find(d => d.id === id) || dogs()[0] || { id:'d1', name:'豆包' }; }
  function sortedDesc(){ return items.slice().sort((a,b) => b.capturedAt - a.capturedAt); }
  function filtered(){
    return sortedDesc().filter(x => (filterDog === 'all' || x.dogId === filterDog) && (filterVis === 'all' || x.visibility === filterVis));
  }
  function haversine(a, b){
    const rad = Math.PI / 180, r = 6371;
    const dLat = (b.lat - a.lat) * rad, dLon = (b.lon - a.lon) * rad;
    const h = Math.sin(dLat/2)**2 + Math.cos(a.lat*rad) * Math.cos(b.lat*rad) * Math.sin(dLon/2)**2;
    return 2 * r * Math.asin(Math.min(1, Math.sqrt(h)));
  }
  function stats(list){
    const ordered = list.slice().sort((a,b) => a.capturedAt - b.capturedAt);
    let km = 0;
    for(let i=1;i<ordered.length;i++) km += haversine(ordered[i-1], ordered[i]);
    const places = new Set(ordered.map(x => `${x.lat.toFixed(2)},${x.lon.toFixed(2)}`)).size;
    return { count: list.length, places, km: km.toFixed(1) };
  }
  function blurCoordinate(lat, lon){
    // 公开足迹仅暴露约 1km 网格，避免泄露精确住址。
    return { lat: Math.round(lat * 100) / 100, lon: Math.round(lon * 100) / 100 };
  }
  function formatDate(ms){
    const d = new Date(ms);
    if(Number.isNaN(d.getTime())) return '未知时间';
    return `${d.getFullYear()}.${String(d.getMonth()+1).padStart(2,'0')}.${String(d.getDate()).padStart(2,'0')} ${String(d.getHours()).padStart(2,'0')}:${String(d.getMinutes()).padStart(2,'0')}`;
  }
  function footprintSummaryText(){
    return items.length ? `${items.length} 处` : '照片足迹';
  }

  // ---------- 缩略图压缩 ----------
  function makeThumb(file){
    return new Promise(resolve => {
      if(!file.type || !file.type.startsWith('image/')) return resolve('');
      const url = URL.createObjectURL(file);
      const img = new Image();
      const done = data => { URL.revokeObjectURL(url); resolve(data); };
      img.onload = () => {
        try{
          const max = 360;
          const scale = Math.min(1, max / Math.max(img.naturalWidth || 1, img.naturalHeight || 1));
          const w = Math.max(1, Math.round((img.naturalWidth || 360) * scale));
          const h = Math.max(1, Math.round((img.naturalHeight || 360) * scale));
          const canvas = document.createElement('canvas');
          canvas.width = w; canvas.height = h;
          canvas.getContext('2d').drawImage(img, 0, 0, w, h);
          // 重新绘制生成的新 JPEG 不携带原始 EXIF，避免缩略图泄露额外信息。
          done(canvas.toDataURL('image/jpeg', 0.72));
        }catch(e){ done(''); }
      };
      img.onerror = () => done(''); // HEIC 等浏览器无法解码时仍保留 EXIF 位置卡片
      img.src = url;
    });
  }

  async function handleFootprintFiles(fileList){
    if(busy) return;
    const files = Array.from(fileList || []).slice(0, 20);
    if(!files.length) return;
    busy = true;
    renderFootprints();
    let added = 0, missing = 0;
    for(const file of files){
      try{
        const meta = parseJpegExif(await file.arrayBuffer());
        if(!meta || meta.latitude === null || meta.longitude === null){ missing++; continue; }
        items.push({
          id: 'fp_' + Date.now() + '_' + Math.random().toString(36).slice(2, 7),
          dogId: importDog,
          placeName: `拍摄地 · ${meta.latitude.toFixed(3)}, ${meta.longitude.toFixed(3)}`,
          lat: meta.latitude,
          lon: meta.longitude,
          capturedAt: meta.timestamp || Date.now(),
          visibility: defaultVis,
          source: 'exif',
          thumb: await makeThumb(file),
        });
        added++;
      }catch(e){ missing++; }
    }
    saveItems();
    busy = false;
    if(typeof toast === 'function') toast(`已生成 ${added} 个足迹${missing ? `；${missing} 张无 EXIF 位置，可手动补点` : ''} 🐾`);
    else alert(`已生成 ${added} 个足迹${missing ? `；${missing} 张无位置信息，可手动补点` : ''}`);
    renderFootprints();
    renderProfileIfAvailable();
  }
  function renderProfileIfAvailable(){ if(typeof renderProfile === 'function') try{ renderProfile(); }catch(e){} }

  function openFootprints(){
    renderFootprints();
    const el = document.getElementById('footprint-view');
    if(el) el.classList.add('open');
  }
  function closeFootprints(){
    showManual = false;
    renderFootprints();
    const el = document.getElementById('footprint-view');
    if(el) el.classList.remove('open');
    renderProfileIfAvailable();
  }

  function renderFootprints(){
    const el = document.getElementById('footprint-view');
    if(!el) return;
    const list = filtered();
    const st = stats(list);
    const chronological = list.slice().sort((a,b) => a.capturedAt - b.capturedAt);
    const mapHtml = renderTrailMap(chronological);
    const dogOptions = dogs().map(d => `<option value="${esc(d.id)}" ${importDog===d.id?'selected':''}>${esc(d.name)}</option>`).join('');
    const filterDogOptions = `<option value="all">全部狗狗</option>` + dogs().map(d => `<option value="${esc(d.id)}" ${filterDog===d.id?'selected':''}>${esc(d.name)}</option>`).join('');
    el.innerHTML = `
      <div class="chat-top fp-top">
        <button class="back-btn" onclick="closeFootprints()" aria-label="返回">‹</button>
        <div class="fp-title"><b>我和狗狗 · 足迹</b><span>PHOTO FOOTPRINTS</span></div>
        <button class="fp-help-btn" onclick="toggleFootprintManual()">+ 补点</button>
      </div>
      <div class="fp-body">
        <div class="fp-hero">
          <div class="fp-hero-kicker">WALK WITH DOGS</div>
          <div class="fp-hero-title">把每一次撒欢，钉在地图上</div>
          <div class="fp-hero-desc">读取照片 EXIF 里的拍摄地点与时间，本地生成你们的共同回忆。原图不会上传。</div>
          <div class="fp-stats">
            <div><b>${st.count}</b><span>照片足迹</span></div>
            <div><b>${st.places}</b><span>地点网格</span></div>
            <div><b>${st.km}</b><span>连线里程 km</span></div>
          </div>
        </div>

        <div class="fp-actions">
          <label class="fp-primary-btn ${busy?'disabled':''}">📷 ${busy ? '正在读取位置…' : '从照片生成足迹'}<input type="file" accept="image/*" multiple ${busy?'disabled':''} onchange="handleFootprintFiles(this.files);this.value=''"></label>
          <button class="fp-secondary-btn" onclick="toggleFootprintManual()">📍 手动补点</button>
        </div>
        <div class="fp-select-row">
          <label>本次关联狗狗 <select onchange="setFootprintImportDog(this.value)" ${busy?'disabled':''}>${dogOptions}</select></label>
          <label>默认可见范围 <select onchange="setFootprintDefaultVis(this.value)" ${busy?'disabled':''}>
            <option value="private" ${defaultVis==='private'?'selected':''}>仅自己（默认）</option>
            <option value="friends" ${defaultVis==='friends'?'selected':''}>好友可见</option>
            <option value="public" ${defaultVis==='public'?'selected':''}>同城公开·模糊</option>
          </select></label>
        </div>
        <div class="fp-tip">💡 微信保存图、截图和未保留原始数据的 HEIC 图通常没有位置信息；可用“手动补点”。公开足迹坐标在展示和外部跳转时模糊到约 1km。</div>

        ${mapHtml}

        <div class="fp-filter-bar">
          <div class="fp-chips">
            ${[['all','全部'],['private','仅自己'],['friends','好友'],['public','公开模糊']].map(([k,t]) => `<button class="fp-chip ${filterVis===k?'active':''}" onclick="setFootprintVisFilter('${k}')">${t}</button>`).join('')}
          </div>
          <select class="fp-dog-filter" onchange="setFootprintDogFilter(this.value)">${filterDogOptions}</select>
        </div>

        ${list.length ? `<div class="fp-list">${list.map(item => renderCard(item)).join('')}</div>` : `
          <div class="fp-empty">
            <div class="fp-empty-icon">🐕</div>
            <b>${items.length ? '当前筛选下还没有足迹' : '还没有你们的足迹'}</b>
            <p>${items.length ? '切换上方筛选条件试试。' : '选择手机里的狗狗照片试试，也可以先载入示例看看地图效果。'}</p>
            ${items.length ? '' : `<button class="fp-sample-btn" onclick="loadSampleFootprints()">✨ 载入示例足迹</button>`}
          </div>`}
      </div>
      ${showManual ? renderManualModal() : ''}
      <input type="hidden" id="fp-manual-dog" value="${esc(importDog)}">
    `;
  }

  function renderTrailMap(chronological){
    if(!chronological.length) return `<div class="fp-map fp-map-empty">🗺️ 添加带位置的照片后，这里会显示你们的足迹轨迹</div>`;
    const shown = chronological.map(x => {
      const p = x.visibility === 'public' ? blurCoordinate(x.lat, x.lon) : { lat: x.lat, lon: x.lon };
      return { item: x, lat: p.lat, lon: p.lon };
    });
    const lats = shown.map(x => x.lat), lons = shown.map(x => x.lon);
    let minLat = Math.min(...lats), maxLat = Math.max(...lats), minLon = Math.min(...lons), maxLon = Math.max(...lons);
    if(maxLat - minLat < 0.01){ minLat -= 0.008; maxLat += 0.008; }
    if(maxLon - minLon < 0.01){ minLon -= 0.008; maxLon += 0.008; }
    const padLat = (maxLat - minLat) * 0.12, padLon = (maxLon - minLon) * 0.12;
    minLat -= padLat; maxLat += padLat; minLon -= padLon; maxLon += padLon;
    const points = shown.map(x => ({
      item: x.item,
      x: (x.lon - minLon) / (maxLon - minLon) * 84 + 8,
      y: (maxLat - x.lat) / (maxLat - minLat) * 78 + 8,
    }));
    const poly = points.map(p => `${p.x.toFixed(1)},${p.y.toFixed(1)}`).join(' ');
    return `<div class="fp-map">
      <div class="fp-map-label">🐾 足迹轨迹 · ${chronological.length} 站</div>
      <svg class="fp-route-svg" viewBox="0 0 100 100" preserveAspectRatio="none"><polyline points="${poly}"/></svg>
      ${points.map((p, idx) => `<button class="fp-map-pin ${selectedId===p.item.id?'selected':''}" style="left:${p.x.toFixed(1)}%;top:${p.y.toFixed(1)}%" onclick="selectFootprintMap('${esc(p.item.id)}')" title="${esc(p.item.placeName)}">
        ${p.item.thumb ? `<img src="${p.item.thumb}" alt="">` : `<span>🐾</span>`}<i>${idx+1}</i>
      </button>`).join('')}
      <div class="fp-map-foot">顺序连线为拍摄时间先后 · 点击标记定位卡片</div>
    </div>`;
  }

  function renderCard(item){
    const dog = dogInfo(item.dogId);
    const pos = item.visibility === 'public' ? blurCoordinate(item.lat, item.lon) : { lat: item.lat, lon: item.lon };
    return `<div class="fp-card ${selectedId===item.id?'selected':''}" id="fp-card-${esc(item.id)}">
      <div class="fp-card-thumb">${item.thumb ? `<img src="${item.thumb}" alt="${esc(item.placeName)}">` : '<span>🐾</span>'}<em>${item.source === 'exif' ? 'EXIF' : item.source === 'manual' ? '手动' : '示例'}</em></div>
      <div class="fp-card-main">
        <div class="fp-card-title">${esc(item.placeName)}</div>
        <div class="fp-card-time">${formatDate(item.capturedAt)} · 和 ${esc(dog.name)}</div>
        <div class="fp-card-meta">📍 ${pos.lat.toFixed(2)}, ${pos.lon.toFixed(2)} <span class="fp-vis fp-vis-${item.visibility}">${VIS_LABEL[item.visibility] || '仅自己'}</span></div>
        <div class="fp-card-actions">
          <button onclick="openAmapFootprint('${esc(item.id)}')">高德查看</button>
          <button onclick="renameFootprint('${esc(item.id)}')">改地名</button>
          <select onchange="setFootprintItemVisibility('${esc(item.id)}',this.value)" aria-label="修改可见范围">
            <option value="private" ${item.visibility==='private'?'selected':''}>仅自己</option>
            <option value="friends" ${item.visibility==='friends'?'selected':''}>好友可见</option>
            <option value="public" ${item.visibility==='public'?'selected':''}>同城公开·模糊</option>
          </select>
          <button class="danger" onclick="deleteFootprint('${esc(item.id)}')">删除</button>
        </div>
      </div>
    </div>`;
  }

  function renderManualModal(){
    const now = new Date(Date.now() - new Date().getTimezoneOffset()*60000).toISOString().slice(0,16);
    const p = PRESETS[0];
    return `<div class="fp-modal-mask" onclick="if(event.target===this)toggleFootprintManual()">
      <div class="fp-modal">
        <div class="fp-modal-title">手动添加足迹</div>
        <div class="fp-modal-sub">用于无 EXIF 的照片、微信转存图或截图。位置只保存在本机。</div>
        <label>关联地点（也可自行修改下方地名）<select onchange="applyFootprintPreset(this.value)">${PRESETS.map((x,i)=>`<option value="${i}">${esc(x.name)}</option>`).join('')}</select></label>
        <label>地点名称<input id="fp-man-place" value="${esc(p.name)}" maxlength="50"></label>
        <div class="fp-grid-2">
          <label>纬度<input id="fp-man-lat" type="number" step="0.0001" value="${p.lat.toFixed(4)}"></label>
          <label>经度<input id="fp-man-lon" type="number" step="0.0001" value="${p.lon.toFixed(4)}"></label>
        </div>
        <label>拍摄日期<input id="fp-man-date" type="datetime-local" value="${now}"></label>
        <div class="fp-grid-2">
          <label>狗狗<select id="fp-man-dog">${dogs().map(d=>`<option value="${esc(d.id)}" ${importDog===d.id?'selected':''}>${esc(d.name)}</option>`).join('')}</select></label>
          <label>可见范围<select id="fp-man-vis"><option value="private">仅自己</option><option value="friends">好友可见</option><option value="public">同城公开·模糊</option></select></label>
        </div>
        <div class="fp-modal-actions"><button class="fp-secondary-btn" onclick="toggleFootprintManual()">取消</button><button class="fp-primary-btn" onclick="saveManualFootprint()">保存足迹</button></div>
      </div>
    </div>`;
  }

  function toggleFootprintManual(){ showManual = !showManual; renderFootprints(); }
  function applyFootprintPreset(index){
    const p = PRESETS[Number(index)] || PRESETS[0];
    const set = (id, val) => { const el = document.getElementById(id); if(el) el.value = val; };
    set('fp-man-place', p.name); set('fp-man-lat', p.lat.toFixed(4)); set('fp-man-lon', p.lon.toFixed(4));
  }
  function saveManualFootprint(){
    const val = id => { const el = document.getElementById(id); return el ? el.value : ''; };
    const name = val('fp-man-place').trim();
    const lat = Number(val('fp-man-lat')), lon = Number(val('fp-man-lon'));
    const ts = val('fp-man-date') ? new Date(val('fp-man-date')).getTime() : Date.now();
    if(!name || !Number.isFinite(lat) || !Number.isFinite(lon) || Math.abs(lat) > 90 || Math.abs(lon) > 180 || (lat===0 && lon===0) || Number.isNaN(ts)){
      if(typeof toast === 'function') toast('请检查地点名称、经纬度和日期'); else alert('请检查输入');
      return;
    }
    items.push({ id:'fp_'+Date.now(), dogId:val('fp-man-dog') || importDog, placeName:name, lat, lon, capturedAt:ts, visibility:val('fp-man-vis') || defaultVis, source:'manual', thumb:'' });
    saveItems();
    showManual = false;
    renderFootprints(); renderProfileIfAvailable();
    if(typeof toast === 'function') toast('足迹已保存 🐾');
  }
  function loadSampleFootprints(){
    const base = Date.now() - 18*24*3600*1000;
    const samples = [
      [PRESETS[0], '徐汇滨江的落日撒欢', 0, 'd1'],
      [PRESETS[1], '世纪公园草坪追飞盘', 6*24, 'd2'],
      [PRESETS[3], '共青森林公园春游', 14*24, 'd1'],
    ];
    samples.forEach(([p, name, days, dogId], idx) => {
      items.push({ id:'sample_'+Date.now()+'_'+idx, dogId, placeName:name, lat:p.lat, lon:p.lon, capturedAt:base + days*3600*1000, visibility:'private', source:'sample', thumb:'' });
    });
    saveItems(); renderFootprints(); renderProfileIfAvailable();
    if(typeof toast === 'function') toast('示例足迹已载入，点卡片可继续修改 🐾');
  }
  function setFootprintImportDog(v){ importDog = v; }
  function setFootprintDefaultVis(v){ defaultVis = v; }
  function setFootprintVisFilter(v){ filterVis = v; renderFootprints(); }
  function setFootprintDogFilter(v){ filterDog = v; renderFootprints(); }
  function selectFootprintMap(id){
    selectedId = id; renderFootprints();
    setTimeout(() => { const el = document.getElementById('fp-card-' + CSS.escape(id)); if(el) el.scrollIntoView({ behavior:'smooth', block:'nearest' }); }, 30);
  }
  function setFootprintItemVisibility(id, vis){
    const item = items.find(x => x.id === id); if(!item) return;
    item.visibility = vis; saveItems(); renderFootprints();
  }
  function renameFootprint(id){
    const item = items.find(x => x.id === id); if(!item) return;
    const next = window.prompt('给这个足迹起个名字（如：徐汇滨江落日）', item.placeName);
    if(next && next.trim()){ item.placeName = next.trim().slice(0, 50); saveItems(); renderFootprints(); }
  }
  function deleteFootprint(id){
    if(!window.confirm('删除这条足迹记录？不会删除你相册里的原图。')) return;
    items = items.filter(x => x.id !== id);
    if(selectedId === id) selectedId = null;
    saveItems(); renderFootprints(); renderProfileIfAvailable();
  }
  function openAmapFootprint(id){
    const item = items.find(x => x.id === id); if(!item) return;
    if(!window.confirm('将在高德地图中查看该位置。公开足迹只使用模糊坐标，是否继续？')) return;
    const pos = item.visibility === 'public' ? blurCoordinate(item.lat, item.lon) : { lat:item.lat, lon:item.lon };
    const url = `https://uri.amap.com/marker?position=${pos.lon},${pos.lat}&name=${encodeURIComponent(item.placeName)}&src=summer&callnative=0`;
    window.open(url, '_blank', 'noopener');
  }

  // 纯函数导出供自动测试；DOM 方法暴露给界面。
  window.SummerEXIF = { parseJpegExif, parseExifDate };
  window.openFootprints = openFootprints;
  window.closeFootprints = closeFootprints;
  window.handleFootprintFiles = handleFootprintFiles;
  window.toggleFootprintManual = toggleFootprintManual;
  window.applyFootprintPreset = applyFootprintPreset;
  window.saveManualFootprint = saveManualFootprint;
  window.loadSampleFootprints = loadSampleFootprints;
  window.setFootprintImportDog = setFootprintImportDog;
  window.setFootprintDefaultVis = setFootprintDefaultVis;
  window.setFootprintVisFilter = setFootprintVisFilter;
  window.setFootprintDogFilter = setFootprintDogFilter;
  window.selectFootprintMap = selectFootprintMap;
  window.setFootprintItemVisibility = setFootprintItemVisibility;
  window.renameFootprint = renameFootprint;
  window.deleteFootprint = deleteFootprint;
  window.openAmapFootprint = openAmapFootprint;
  window.footprintSummaryText = footprintSummaryText;
})();
