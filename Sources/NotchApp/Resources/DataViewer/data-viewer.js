(function () {
  'use strict';

  const stage = document.getElementById('stage');
  let rawText = '';
  let format = 'json';
  let parsedData = null;
  let tableData = null;
  let isOpenAPI = false;
  let currentMode = 'tree';
  let isMinified = false;
  let matches = [];
  let activeMatchIndex = -1;
  let lastQuery = '';
  let sortCol = -1;
  let sortAsc = true;

  function post(payload) {
    if (window.webkit && window.webkit.messageHandlers && window.webkit.messageHandlers.noolData) {
      window.webkit.messageHandlers.noolData.postMessage(payload);
    }
  }

  function copyText(text, notice) {
    post({ type: 'copy', text: String(text), notice: notice || 'Скопировано в буфер' });
  }

  function escapeHTML(str) {
    return String(str)
      .replace(/&/g, '&amp;')
      .replace(/</g, '&lt;')
      .replace(/>/g, '&gt;')
      .replace(/"/g, '&quot;');
  }

  function formatPath(base, key, isArray) {
    if (isArray) return `${base}[${key}]`;
    return /^[A-Za-z_$][A-Za-z0-9_$]*$/.test(key) ? `${base}.${key}` : `${base}[${JSON.stringify(key)}]`;
  }

  function isTabularArray(val) {
    if (!Array.isArray(val) || val.length === 0) return false;
    const sample = val.slice(0, 20);
    return sample.every(item => item && typeof item === 'object' && !Array.isArray(item));
  }

  function arrayToTable(arr) {
    const keySet = new Set();
    for (const row of arr.slice(0, 500)) {
      if (row && typeof row === 'object' && !Array.isArray(row)) {
        for (const k of Object.keys(row)) keySet.add(k);
      }
    }
    const headers = Array.from(keySet);
    const rows = arr.map(row => headers.map(h => {
      const v = row && typeof row === 'object' ? row[h] : undefined;
      if (v === null || v === undefined) return '';
      if (typeof v === 'object') return JSON.stringify(v);
      return String(v);
    }));
    return { headers, rows };
  }

  function renderTreeNode(key, value, path, isArrayItem, depth) {
    const isObj = value !== null && typeof value === 'object';
    if (!isObj) {
      const row = document.createElement('div');
      row.className = 'tree-leaf';
      const keyHtml = key !== null
        ? `<span class="t-key" title="Кликните, чтобы скопировать путь">${escapeHTML(String(key))}</span><span class="t-colon">: </span>`
        : '';
      let valClass = 't-str';
      let valText = '';
      if (typeof value === 'string') {
        valClass = 't-str';
        valText = JSON.stringify(value);
      } else if (typeof value === 'number') {
        valClass = 't-num';
        valText = String(value);
      } else if (typeof value === 'boolean') {
        valClass = 't-bool';
        valText = String(value);
      } else {
        valClass = 't-null';
        valText = 'null';
      }
      row.innerHTML = `${keyHtml}<span class="${valClass}" title="Кликните, чтобы скопировать значение">${escapeHTML(valText)}</span>`;
      const keyEl = row.querySelector('.t-key');
      if (keyEl) {
        keyEl.addEventListener('click', (e) => {
          e.stopPropagation();
          copyText(path, `Путь скопирован: ${path}`);
        });
      }
      const valEl = row.querySelector(`.${valClass}`);
      if (valEl) {
        valEl.addEventListener('click', (e) => {
          e.stopPropagation();
          copyText(typeof value === 'string' ? value : valText, 'Значение скопировано');
        });
      }
      return row;
    }

    const isArr = Array.isArray(value);
    const entries = isArr ? value.map((v, i) => [i, v]) : Object.entries(value);
    const details = document.createElement('details');
    details.className = 'tree-branch';
    details.open = depth < 2 || entries.length <= 6;

    const summary = document.createElement('summary');
    summary.className = 'tree-summary';
    const keyHtml = key !== null
      ? `<span class="t-key">${escapeHTML(String(key))}</span><span class="t-colon">: </span>`
      : '';
    const openBrace = isArr ? '[' : '{';
    const closeBrace = isArr ? ']' : '}';
    const countLabel = isArr ? `${entries.length} items` : `${entries.length} keys`;
    summary.innerHTML = `${keyHtml}<span class="t-brace">${openBrace}</span><span class="t-meta">${countLabel}</span><span class="t-brace">${closeBrace}</span>`;

    const copyBtn = document.createElement('button');
    copyBtn.className = 'tree-copy-btn';
    copyBtn.textContent = 'Copy';
    copyBtn.title = `Скопировать ${path}`;
    copyBtn.addEventListener('click', (e) => {
      e.preventDefault();
      e.stopPropagation();
      copyText(JSON.stringify(value, null, 2), `Скопирован узел ${path}`);
    });
    summary.appendChild(copyBtn);
    details.appendChild(summary);

    const children = document.createElement('div');
    children.className = 'tree-children';
    // Lazy render large branches when opened
    let rendered = false;
    function ensureRendered() {
      if (rendered) return;
      rendered = true;
      const limit = 400;
      const slice = entries.slice(0, limit);
      for (const [k, v] of slice) {
        const childPath = formatPath(path, String(k), isArr);
        children.appendChild(renderTreeNode(k, v, childPath, isArr, depth + 1));
      }
      if (entries.length > limit) {
        const more = document.createElement('button');
        more.className = 'sw-mini-btn tree-more-btn';
        more.textContent = `Показать остальные (${entries.length - limit})…`;
        more.addEventListener('click', () => {
          more.remove();
          for (const [k, v] of entries.slice(limit)) {
            const childPath = formatPath(path, String(k), isArr);
            children.appendChild(renderTreeNode(k, v, childPath, isArr, depth + 1));
          }
        });
        children.appendChild(more);
      }
    }

    if (details.open) {
      ensureRendered();
    } else {
      details.addEventListener('toggle', () => {
        if (details.open) ensureRendered();
      });
    }

    details.appendChild(children);
    return details;
  }

  function renderTree() {
    stage.innerHTML = '';
    if (parsedData === null || parsedData === undefined) {
      stage.innerHTML = '<div class="empty-state">Не удалось построить дерево — переключитесь на режим «Код».</div>';
      return;
    }
    const wrap = document.createElement('div');
    wrap.className = 'tree-root';
    wrap.appendChild(renderTreeNode(null, parsedData, '$', false, 0));
    stage.appendChild(wrap);
  }

  function highlightJSON(text) {
    const escaped = escapeHTML(text);
    return escaped.replace(
      /(&quot;(?:\\u[a-fA-F0-9]{4}|\\[^u]|[^\\&]|&(?!quot;))*&quot;(\s*:)?|\b(?:true|false|null)\b|-?\d+(?:\.\d*)?(?:[eE][+\-]?\d+)?)/g,
      (match) => {
        if (match.startsWith('&quot;')) {
          return match.endsWith(':') ? `<span class="t-key">${match}</span>` : `<span class="t-str">${match}</span>`;
        }
        if (/true|false/.test(match)) return `<span class="t-bool">${match}</span>`;
        if (/null/.test(match)) return `<span class="t-null">${match}</span>`;
        return `<span class="t-num">${match}</span>`;
      }
    );
  }

  function renderCode() {
    stage.innerHTML = '';
    let display = rawText;
    if ((format === 'json' || format === 'ndjson') && parsedData !== null) {
      try {
        display = isMinified ? JSON.stringify(parsedData) : JSON.stringify(parsedData, null, 2);
      } catch (_) {
        display = rawText;
      }
    }
    const lines = display.split('\n');
    const pre = document.createElement('div');
    pre.className = 'code-view';
    const isJsonLike = format === 'json' || format === 'ndjson';
    const maxHighlightLines = 5000;
    const htmlLines = lines.map((line, idx) => {
      const content = (isJsonLike && lines.length <= maxHighlightLines) ? highlightJSON(line) : escapeHTML(line);
      return `<div class="code-line"><span class="line-no">${idx + 1}</span><span class="line-text">${content || ' '}</span></div>`;
    });
    pre.innerHTML = htmlLines.join('');
    stage.appendChild(pre);
  }

  function renderTable() {
    stage.innerHTML = '';
    if (!tableData || !tableData.headers.length) {
      stage.innerHTML = '<div class="empty-state">Табличное представление недоступно для этих данных.</div>';
      return;
    }
    const wrap = document.createElement('div');
    wrap.className = 'table-wrap';
    const rows = tableData.rows.slice();
    if (sortCol >= 0) {
      rows.sort((a, b) => {
        const av = a[sortCol] ?? '';
        const bv = b[sortCol] ?? '';
        const an = Number(av);
        const bn = Number(bv);
        if (av !== '' && bv !== '' && !Number.isNaN(an) && !Number.isNaN(bn)) {
          return sortAsc ? an - bn : bn - an;
        }
        return sortAsc ? av.localeCompare(bv) : bv.localeCompare(av);
      });
    }

    const table = document.createElement('table');
    table.className = 'data-table';
    const thead = document.createElement('thead');
    const tr = document.createElement('tr');
    const idxTh = document.createElement('th');
    idxTh.textContent = '#';
    idxTh.className = 'col-idx';
    tr.appendChild(idxTh);

    tableData.headers.forEach((h, i) => {
      const th = document.createElement('th');
      const arrow = sortCol === i ? (sortAsc ? ' ▲' : ' ▼') : '';
      th.textContent = h + arrow;
      th.className = 'sortable';
      th.addEventListener('click', () => {
        if (sortCol === i) sortAsc = !sortAsc;
        else { sortCol = i; sortAsc = true; }
        renderTable();
      });
      tr.appendChild(th);
    });
    thead.appendChild(tr);
    table.appendChild(thead);

    const tbody = document.createElement('tbody');
    const maxRows = 2000;
    const visibleRows = rows.slice(0, maxRows);
    for (let r = 0; r < visibleRows.length; r++) {
      const rowEl = document.createElement('tr');
      const numTd = document.createElement('td');
      numTd.className = 'col-idx';
      numTd.textContent = String(r + 1);
      rowEl.appendChild(numTd);
      for (let c = 0; c < tableData.headers.length; c++) {
        const td = document.createElement('td');
        td.textContent = visibleRows[r][c] ?? '';
        rowEl.appendChild(td);
      }
      tbody.appendChild(rowEl);
    }
    table.appendChild(tbody);
    wrap.appendChild(table);
    if (rows.length > maxRows) {
      const note = document.createElement('div');
      note.className = 'table-note';
      note.textContent = `Показаны первые ${maxRows} из ${rows.length} строк.`;
      wrap.appendChild(note);
    }
    stage.appendChild(wrap);
  }

  function renderCurrentMode() {
    clearHighlights();
    if (currentMode === 'swagger' && isOpenAPI && parsedData) {
      window.NoolSwagger.renderSwagger(
        stage,
        parsedData,
        copyText,
        (req) => post({ type: 'httpRequest', ...req }),
        (requestId) => post({ type: 'cancelHttpRequest', requestId })
      );
    } else if (currentMode === 'table' && tableData) {
      renderTable();
    } else if (currentMode === 'code') {
      renderCode();
    } else {
      renderTree();
    }
    if (lastQuery) {
      runSearch(lastQuery);
    }
  }

  function clearHighlights() {
    const marks = stage.querySelectorAll('mark.nool-find');
    for (const m of marks) {
      const parent = m.parentNode;
      if (!parent) continue;
      parent.replaceChild(document.createTextNode(m.textContent || ''), m);
      parent.normalize();
    }
    matches = [];
    activeMatchIndex = -1;
  }

  function revealAncestors(el) {
    let cur = el.parentElement;
    while (cur) {
      if (cur.tagName === 'DETAILS') cur.open = true;
      cur = cur.parentElement;
    }
  }

  function highlightActive() {
    matches.forEach((m, i) => m.classList.toggle('active', i === activeMatchIndex));
    if (activeMatchIndex >= 0 && matches[activeMatchIndex]) {
      const target = matches[activeMatchIndex];
      revealAncestors(target);
      target.scrollIntoView({ behavior: 'smooth', block: 'center' });
    }
    post({ type: 'search', count: matches.length, index: activeMatchIndex >= 0 ? activeMatchIndex + 1 : 0 });
  }

  function runSearch(query) {
    lastQuery = query || '';
    clearHighlights();
    const q = lastQuery.trim();
    if (!q) {
      post({ type: 'search', count: 0, index: 0 });
      return;
    }
    const lower = q.toLowerCase();
    const walker = document.createTreeWalker(stage, NodeFilter.SHOW_TEXT);
    const textNodes = [];
    let node;
    while ((node = walker.nextNode())) {
      if (!node.nodeValue || !node.nodeValue.trim()) continue;
      if (node.parentElement && node.parentElement.closest('button, select, input')) continue;
      if (node.nodeValue.toLowerCase().includes(lower)) textNodes.push(node);
    }
    for (const tn of textNodes) {
      const val = tn.nodeValue;
      const lowerVal = val.toLowerCase();
      const frag = document.createDocumentFragment();
      let pos = 0;
      while (true) {
        const idx = lowerVal.indexOf(lower, pos);
        if (idx === -1) break;
        if (idx > pos) frag.appendChild(document.createTextNode(val.slice(pos, idx)));
        const mark = document.createElement('mark');
        mark.className = 'nool-find';
        mark.textContent = val.slice(idx, idx + q.length);
        frag.appendChild(mark);
        matches.push(mark);
        pos = idx + q.length;
        if (matches.length >= 1500) break;
      }
      if (pos < val.length) frag.appendChild(document.createTextNode(val.slice(pos)));
      if (tn.parentNode) tn.parentNode.replaceChild(frag, tn);
      if (matches.length >= 1500) break;
    }
    activeMatchIndex = matches.length ? 0 : -1;
    highlightActive();
  }

  async function boot() {
    try {
      const resp = await fetch('/document.json');
      if (!resp.ok) throw new Error('Не удалось загрузить содержимое документа.');
      const payload = await resp.json();
      rawText = payload.text || '';
      format = payload.format || 'json';
      let parseError = null;

      try {
        if (format === 'json') {
          parsedData = JSON.parse(rawText);
        } else if (format === 'ndjson') {
          parsedData = rawText.split(/\r?\n/).filter(l => l.trim()).map(l => JSON.parse(l));
        } else if (format === 'yaml') {
          parsedData = window.NoolParsers.parseYAML(rawText);
        } else if (format === 'toml') {
          parsedData = window.NoolParsers.parseTOML(rawText);
        } else if (format === 'xml') {
          parsedData = window.NoolParsers.parseXML(rawText);
        } else if (format === 'csv' || format === 'tsv') {
          tableData = window.NoolParsers.parseCSV(rawText, format === 'tsv' ? '\t' : ',');
          parsedData = tableData.rows.map(r => {
            const o = {};
            tableData.headers.forEach((h, i) => { o[h] = r[i] ?? ''; });
            return o;
          });
        }
      } catch (err) {
        parseError = err && err.message ? err.message : 'Ошибка разбора';
        parsedData = null;
      }

      if (!tableData && isTabularArray(parsedData)) {
        tableData = arrayToTable(parsedData);
      }

      isOpenAPI = Boolean(
        parsedData && typeof parsedData === 'object' && !Array.isArray(parsedData) &&
        (typeof parsedData.openapi === 'string' || typeof parsedData.swagger === 'string')
      );

      const availableModes = [];
      if (isOpenAPI) availableModes.push('swagger');
      if (parsedData !== null) availableModes.push('tree');
      if (tableData && tableData.headers.length) availableModes.push('table');
      availableModes.push('code');

      if (isOpenAPI) currentMode = 'swagger';
      else if (format === 'csv' || format === 'tsv') currentMode = 'table';
      else if (parsedData !== null) currentMode = 'tree';
      else currentMode = 'code';

      renderCurrentMode();

      let summary = '';
      if (isOpenAPI) {
        const epCount = Object.values(parsedData.paths || {}).reduce((acc, p) => {
          if (!p || typeof p !== 'object') return acc;
          return acc + Object.keys(p).filter(k => ['get','post','put','patch','delete','options','head'].includes(k)).length;
        }, 0);
        summary = `${parsedData.openapi ? 'OpenAPI ' + parsedData.openapi : 'Swagger ' + parsedData.swagger} · ${epCount} endpoints`;
      } else if (tableData && (format === 'csv' || format === 'tsv')) {
        summary = `${tableData.rows.length} строк · ${tableData.headers.length} колонок`;
      } else if (Array.isArray(parsedData)) {
        summary = `Массив · ${parsedData.length} элементов`;
      } else if (parsedData && typeof parsedData === 'object') {
        summary = `Объект · ${Object.keys(parsedData).length} ключей`;
      } else if (parseError) {
        summary = `Ошибка разбора: ${parseError}`;
      }

      post({
        type: 'ready',
        modes: availableModes,
        defaultMode: currentMode,
        isOpenAPI,
        summary,
        parseError
      });
    } catch (err) {
      post({ type: 'error', message: err && err.message ? err.message : 'Ошибка загрузки' });
    }
  }

  window.noolData = {
    setMode(mode) {
      currentMode = mode;
      renderCurrentMode();
    },
    setZoom(factor) {
      document.documentElement.style.fontSize = `${Math.round(13 * factor)}px`;
    },
    expandAll() {
      stage.querySelectorAll('details').forEach(d => { d.open = true; });
    },
    collapseAll() {
      const all = stage.querySelectorAll('details');
      all.forEach((d, idx) => { d.open = idx === 0; });
    },
    toggleMinify() {
      isMinified = !isMinified;
      if (currentMode === 'code') renderCode();
      return isMinified;
    },
    copyFormatted() {
      if (parsedData !== null && (format === 'json' || format === 'ndjson')) {
        copyText(JSON.stringify(parsedData, null, 2), 'Отформатированный JSON скопирован');
      } else {
        copyText(rawText, 'Содержимое скопировано');
      }
    },
    search: runSearch,
    findNext() {
      if (!matches.length) return;
      activeMatchIndex = (activeMatchIndex + 1) % matches.length;
      highlightActive();
    },
    findPrev() {
      if (!matches.length) return;
      activeMatchIndex = (activeMatchIndex - 1 + matches.length) % matches.length;
      highlightActive();
    },
    clearSearch() {
      lastQuery = '';
      clearHighlights();
      post({ type: 'search', count: 0, index: 0 });
    },
    receiveHttpResponse(resp) {
      if (window.NoolSwagger && window.NoolSwagger.receiveHttpResponse) {
        window.NoolSwagger.receiveHttpResponse(resp);
      }
    }
  };

  boot();
})();
