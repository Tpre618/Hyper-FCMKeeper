(() => {
  'use strict';

  const MODULE_ID = 'gms_cn_complete';
  const MODDIR = `/data/adb/modules/${MODULE_ID}`;
  const CONF = `${MODDIR}/common/config.conf`;
  const WEBUI = `${MODDIR}/tools/webui.sh`;
  const KSU = (typeof ksu !== 'undefined') ? ksu : (window.ksu || null);
  const $ = (id) => document.getElementById(id);

  let callbackCounter = 0;
  let apps = [];
  let selected = new Set();
  let search = '';
  let busy = false;

  function exec(command, options = {}, timeoutMs = 30000) {
    return new Promise((resolve, reject) => {
      if (!KSU || typeof KSU.exec !== 'function') {
        reject(new Error('KSU API 不可用'));
        return;
      }
      const callback = `hf_cb_${Date.now()}_${callbackCounter++}`;
      let settled = false;
      const timer = setTimeout(() => {
        if (settled) return;
        settled = true;
        delete window[callback];
        reject(new Error('执行超时，请重试'));
      }, timeoutMs);
      window[callback] = (errno, stdout, stderr) => {
        if (settled) return;
        settled = true;
        clearTimeout(timer);
        delete window[callback];
        resolve({ errno: Number(errno), stdout: stdout || '', stderr: stderr || '' });
      };
      try {
        KSU.exec(command, JSON.stringify(options), callback);
      } catch (error) {
        if (settled) return;
        settled = true;
        clearTimeout(timer);
        delete window[callback];
        reject(error);
      }
    });
  }

  function listUserPackages() {
    if (!KSU) return null;
    try {
      if (typeof KSU.pm === 'function') {
        const pm = KSU.pm();
        if (pm && typeof pm.listPackages === 'function') {
          return JSON.parse(pm.listPackages('user'));
        }
      }
      if (typeof KSU.listPackages === 'function') {
        return JSON.parse(KSU.listPackages('user'));
      }
    } catch (error) {}
    return null;
  }

  function getPackagesInfo(packages) {
    if (!KSU || !packages.length) return [];
    try {
      if (typeof KSU.pm === 'function') {
        const pm = KSU.pm();
        if (pm && typeof pm.getPackagesInfo === 'function') {
          return JSON.parse(pm.getPackagesInfo(JSON.stringify(packages)));
        }
      }
      if (typeof KSU.getPackagesInfo === 'function') {
        return JSON.parse(KSU.getPackagesInfo(JSON.stringify(packages)));
      }
    } catch (error) {}
    return [];
  }

  function parseWakePackages(text) {
    const match = text.match(/^\s*WAKE_PACKAGES=(.*)$/m);
    if (!match) return [];
    let value = match[1].trim();
    if ((value.startsWith('"') && value.endsWith('"')) || (value.startsWith("'") && value.endsWith("'"))) {
      value = value.slice(1, -1);
    } else {
      const hashIdx = value.indexOf(' #');
      if (hashIdx >= 0) value = value.slice(0, hashIdx).trim();
    }
    return value.split(/\s+/).filter((pkg) => /^[A-Za-z0-9_.]+$/.test(pkg));
  }

  function parseReceivers(output) {
    const result = new Set();
    for (const line of output.split(/\r?\n/)) {
      const trimmed = line.trim();
      if (!trimmed.includes('/')) continue;
      const pkg = trimmed.split('/')[0];
      if (/^[A-Za-z0-9_.]+$/.test(pkg)) result.add(pkg);
    }
    return [...result];
  }

  function updateCounters() {
    $('selInfo').textContent = `已选 ${selected.size} / ${apps.length}`;
    $('wakeCount').textContent = String(selected.size);
  }

  function showToast(message, kind = '') {
    const toast = $('toast');
    toast.textContent = message;
    toast.className = `toast show ${kind}`.trim();
    clearTimeout(showToast.timer);
    showToast.timer = setTimeout(() => {
      toast.className = 'toast';
    }, 2600);
  }

  function getFilteredApps() {
    const query = search.trim().toLowerCase();
    if (!query) return apps;
    return apps.filter((app) =>
      app.label.toLowerCase().includes(query) || app.pkg.toLowerCase().includes(query)
    );
  }

  function render() {
    const list = $('appList');
    const empty = $('empty');
    const filtered = getFilteredApps();
    list.innerHTML = '';

    if (!filtered.length) {
      empty.hidden = false;
      empty.textContent = apps.length ? '没有匹配的应用' : '没有检测到可用的 FCM 应用';
      updateCounters();
      return;
    }
    empty.hidden = true;

    const fragment = document.createDocumentFragment();
    for (const app of filtered) {
      const row = document.createElement('label');
      row.className = 'app-row' + (selected.has(app.pkg) ? ' selected' : '');

      const icon = document.createElement('div');
      icon.className = 'app-icon';
      const fallback = document.createElement('span');
      fallback.textContent = (app.label || app.pkg).trim().charAt(0).toUpperCase() || '?';
      icon.appendChild(fallback);
      const img = document.createElement('img');
      img.src = `ksu://icon/${app.pkg}`;
      img.alt = '';
      img.loading = 'lazy';
      img.onload = () => { fallback.style.display = 'none'; };
      img.onerror = () => { img.remove(); };
      icon.appendChild(img);

      const meta = document.createElement('div');
      meta.className = 'app-meta';
      const label = document.createElement('div');
      label.className = 'app-label';
      label.textContent = app.label;
      const pkg = document.createElement('div');
      pkg.className = 'app-pkg';
      pkg.textContent = app.pkg;
      meta.appendChild(label);
      meta.appendChild(pkg);

      const badges = document.createElement('div');
      badges.className = 'badges';
      if (!app.detected) {
        const badge = document.createElement('span');
        badge.className = 'badge';
        badge.textContent = '未检测到';
        badges.appendChild(badge);
      }
      if (app.isSystem === true) {
        const badge = document.createElement('span');
        badge.className = 'badge system';
        badge.textContent = '系统';
        badges.appendChild(badge);
      }
      if (badges.childNodes.length) meta.appendChild(badges);

      const checkbox = document.createElement('input');
      checkbox.type = 'checkbox';
      checkbox.checked = selected.has(app.pkg);
      checkbox.addEventListener('change', () => {
        if (checkbox.checked) selected.add(app.pkg);
        else selected.delete(app.pkg);
        row.classList.toggle('selected', checkbox.checked);
        updateCounters();
      });

      row.appendChild(icon);
      row.appendChild(meta);
      row.appendChild(checkbox);
      fragment.appendChild(row);
    }
    list.appendChild(fragment);
    updateCounters();
  }

  async function loadStatus() {
    try {
      const result = await exec(`sh ${WEBUI} status`);
      if (result.errno !== 0) throw new Error(result.stderr || '状态读取失败');
      const status = JSON.parse(result.stdout);
      $('version').textContent = status.version || 'v—';
      $('svc').textContent = status.service ? '运行中' : '未运行';
      $('fcm').textContent = String(status.fcm ?? '—');
      $('uid').textContent = status.gms_uid || '—';
    } catch (error) {
      $('svc').textContent = '—';
      $('fcm').textContent = '—';
      $('uid').textContent = '—';
    }
  }

  async function loadData() {
    $('empty').hidden = false;
    $('empty').textContent = '正在检测 FCM 应用...';
    $('appList').innerHTML = '';
    try {
      const [configResult, receiverResult] = await Promise.all([
        exec(`cat ${CONF}`),
        exec('cmd package query-receivers --brief -a com.google.android.c2dm.intent.RECEIVE')
      ]);
      if (configResult.errno !== 0) throw new Error(configResult.stderr || '读取配置失败');
      if (receiverResult.errno !== 0) throw new Error(receiverResult.stderr || '检测 FCM 应用失败');

      selected = new Set(parseWakePackages(configResult.stdout));
      const allFcm = parseReceivers(receiverResult.stdout);

      let userPackages = listUserPackages();
      if (!userPackages) {
        const userResult = await exec('pm list packages -3');
        if (userResult.errno === 0) {
          userPackages = userResult.stdout
            .split(/\r?\n/)
            .map((line) => line.trim().replace(/^package:/, ''))
            .filter(Boolean);
        }
      }
      const userSet = userPackages ? new Set(userPackages) : null;
      const detected = userSet ? allFcm.filter((pkg) => userSet.has(pkg)) : allFcm;
      const detectedSet = new Set(detected);
      const union = [...new Set([...detected, ...selected])];

      const infoMap = new Map();
      for (const info of getPackagesInfo(union)) {
        if (info && info.packageName && !info.error && !infoMap.has(info.packageName)) {
          infoMap.set(info.packageName, info);
        }
      }

      apps = union.map((pkg) => {
        const info = infoMap.get(pkg);
        return {
          pkg,
          label: (info && (info.appLabel || info.label || info.name)) || pkg,
          detected: detectedSet.has(pkg),
          isSystem: info ? info.isSystem : null,
          hasInfo: Boolean(info)
        };
      }).sort((a, b) => a.label.localeCompare(b.label, 'zh-CN') || a.pkg.localeCompare(b.pkg));

      render();
      await loadStatus();
    } catch (error) {
      $('empty').hidden = false;
      $('empty').textContent = `加载失败：${error.message || error}`;
    }
  }

  function setBusy(value) {
    busy = value;
    for (const id of ['save', 'refresh', 'selectAll', 'clearAll']) {
      const button = $(id);
      if (button) button.disabled = value;
    }
    $('save').textContent = value ? '应用中...' : '保存并应用';
  }

  async function saveSelection() {
    if (busy) return;
    setBusy(true);
    try {
      const packages = [...selected];
      const command = `sh ${WEBUI} apply${packages.length ? ' ' + packages.join(' ') : ''}`;
      const result = await exec(command);
      if (result.errno !== 0) throw new Error(result.stderr || '保存失败');
      showToast('已保存并应用', 'success');
      await loadStatus();
    } catch (error) {
      showToast(`保存失败：${error.message || error}`, 'error');
    } finally {
      setBusy(false);
    }
  }

  function init() {
    if (!KSU) {
      $('empty').hidden = false;
      $('empty').textContent = '请在 SukiSU / KernelSU 管理器中打开此 WebUI';
      for (const id of ['save', 'refresh', 'selectAll', 'clearAll']) {
        const button = $(id);
        if (button) button.disabled = true;
      }
      return;
    }

    $('search').addEventListener('input', (event) => {
      search = event.target.value || '';
      render();
    });
    $('refresh').addEventListener('click', () => {
      if (busy) return;
      loadData();
    });
    const updateSelectAllLabel = () => {
      $('selectAll').textContent = search.trim() ? '全选搜索结果' : '全选';
    };
    $('search').addEventListener('input', updateSelectAllLabel);
    $('selectAll').addEventListener('click', () => {
      for (const app of getFilteredApps()) selected.add(app.pkg);
      render();
    });
    $('clearAll').addEventListener('click', () => {
      selected.clear();
      render();
    });
    $('save').addEventListener('click', saveSelection);

    loadData();
  }

  // 禁止 WebView 内双指捏合/双击缩放，保持固定比例
  document.addEventListener('gesturestart', (e) => e.preventDefault(), { passive: false });
  document.addEventListener('touchmove', (e) => {
    if (e.touches && e.touches.length > 1) e.preventDefault();
  }, { passive: false });

  if (document.readyState === 'loading') {
    document.addEventListener('DOMContentLoaded', init);
  } else {
    init();
  }
})();
