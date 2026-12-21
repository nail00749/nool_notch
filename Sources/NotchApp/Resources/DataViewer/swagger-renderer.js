// Interactive Swagger 2.0 / OpenAPI 3.x explorer with domain picker, auth, and native Try-it-out runner.
(function (global) {
  'use strict';

  const HTTP_METHODS = ['get', 'post', 'put', 'patch', 'delete', 'options', 'head'];
  const pendingCallbacks = new Map();
  let reqSeq = 1;

  function escapeHTML(str) {
    return String(str)
      .replace(/&/g, '&amp;')
      .replace(/</g, '&lt;')
      .replace(/>/g, '&gt;')
      .replace(/"/g, '&quot;');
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

  function formatBytes(bytes) {
    if (bytes < 1024) return `${bytes} B`;
    if (bytes < 1024 * 1024) return `${(bytes / 1024).toFixed(1)} KB`;
    return `${(bytes / (1024 * 1024)).toFixed(2)} MB`;
  }

  function resolveRef(spec, ref, seen) {
    if (!ref || typeof ref !== 'string' || !ref.startsWith('#/')) return null;
    if (seen && seen.has(ref)) return { $circularRef: ref };
    const parts = ref.slice(2).split('/').map(p => p.replace(/~1/g, '/').replace(/~0/g, '~'));
    let cur = spec;
    for (const p of parts) {
      if (cur && typeof cur === 'object' && Object.prototype.hasOwnProperty.call(cur, p)) cur = cur[p];
      else return null;
    }
    return cur;
  }

  function generateExample(spec, schema, seen = new Set(), depth = 0) {
    if (!schema || typeof schema !== 'object' || depth > 6) return null;
    if (schema.example !== undefined) return schema.example;
    if (schema.default !== undefined) return schema.default;
    if (schema.$ref) {
      if (seen.has(schema.$ref)) return '<circular>';
      const nextSeen = new Set(seen);
      nextSeen.add(schema.$ref);
      const target = resolveRef(spec, schema.$ref, seen);
      return target ? generateExample(spec, target, nextSeen, depth + 1) : null;
    }
    if (Array.isArray(schema.allOf)) {
      const merged = {};
      for (const sub of schema.allOf) {
        const ex = generateExample(spec, sub, seen, depth + 1);
        if (ex && typeof ex === 'object' && !Array.isArray(ex)) Object.assign(merged, ex);
      }
      return merged;
    }
    if (Array.isArray(schema.oneOf) && schema.oneOf.length) return generateExample(spec, schema.oneOf[0], seen, depth + 1);
    if (Array.isArray(schema.anyOf) && schema.anyOf.length) return generateExample(spec, schema.anyOf[0], seen, depth + 1);
    if (Array.isArray(schema.enum) && schema.enum.length) return schema.enum[0];

    const type = schema.type || (schema.properties ? 'object' : (schema.items ? 'array' : 'string'));
    if (type === 'object') {
      const out = {};
      for (const [k, v] of Object.entries(schema.properties || {})) {
        out[k] = generateExample(spec, v, seen, depth + 1);
      }
      return out;
    }
    if (type === 'array') return [generateExample(spec, schema.items || { type: 'string' }, seen, depth + 1)];
    if (type === 'integer' || type === 'number') return 0;
    if (type === 'boolean') return true;
    if (schema.format === 'date-time') return '2026-01-01T00:00:00Z';
    if (schema.format === 'date') return '2026-01-01';
    if (schema.format === 'email') return 'user@example.com';
    if (schema.format === 'uuid') return '3fa85f64-5717-4562-b3fc-2c963f66afa6';
    if (schema.format === 'uri' || schema.format === 'url') return 'https://example.com';
    return 'string';
  }

  function schemaTypeLabel(schema) {
    if (!schema || typeof schema !== 'object') return 'any';
    if (schema.$ref) return schema.$ref.split('/').pop();
    if (schema.type === 'array') return schemaTypeLabel(schema.items) + '[]';
    if (schema.enum) return `enum(${schema.enum.slice(0, 4).join(' | ')}${schema.enum.length > 4 ? '…' : ''})`;
    const base = schema.type || (schema.properties ? 'object' : 'any');
    return schema.format ? `${base}<${schema.format}>` : base;
  }

  function renderSchemaProperties(spec, schema, seen = new Set(), depth = 0) {
    if (!schema || typeof schema !== 'object') return '';
    if (depth > 5) return '<div class="sw-muted">…</div>';
    if (schema.$ref) {
      const name = schema.$ref.split('/').pop();
      if (seen.has(schema.$ref)) return `<span class="sw-type">${escapeHTML(name)} (ref)</span>`;
      const nextSeen = new Set(seen);
      nextSeen.add(schema.$ref);
      const resolved = resolveRef(spec, schema.$ref, seen);
      if (!resolved) return `<span class="sw-type">${escapeHTML(name)}</span>`;
      return `<div class="sw-ref-name">${escapeHTML(name)}</div>` + renderSchemaProperties(spec, resolved, nextSeen, depth + 1);
    }
    if (Array.isArray(schema.allOf)) return schema.allOf.map(s => renderSchemaProperties(spec, s, seen, depth + 1)).join('');
    if (schema.type === 'array' && schema.items) {
      return `<div class="sw-muted">Array of:</div><div class="sw-nested">${renderSchemaProperties(spec, schema.items, seen, depth + 1)}</div>`;
    }
    const props = schema.properties;
    if (!props || typeof props !== 'object') return `<span class="sw-type">${escapeHTML(schemaTypeLabel(schema))}</span>`;
    const required = new Set(Array.isArray(schema.required) ? schema.required : []);
    let html = '<div class="sw-props">';
    for (const [name, prop] of Object.entries(props)) {
      const req = required.has(name) ? '<span class="sw-req">*</span>' : '';
      const desc = prop && prop.description ? `<div class="sw-prop-desc">${escapeHTML(prop.description)}</div>` : '';
      html += `<div class="sw-prop-row">
        <div class="sw-prop-head">
          <code class="sw-prop-name">${escapeHTML(name)}${req}</code>
          <span class="sw-type">${escapeHTML(schemaTypeLabel(prop))}</span>
        </div>
        ${desc}
      </div>`;
    }
    html += '</div>';
    return html;
  }

  function getServers(spec) {
    const out = [];
    if (Array.isArray(spec.servers) && spec.servers.length) {
      for (const s of spec.servers) {
        if (!s || !s.url) continue;
        let resolved = s.url;
        if (s.variables && typeof s.variables === 'object') {
          for (const [k, v] of Object.entries(s.variables)) {
            if (v && v.default !== undefined) resolved = resolved.replace(`{${k}}`, String(v.default));
          }
        }
        out.push({ url: resolved, description: s.description || '' });
      }
    } else if (spec.host) {
      const schemes = Array.isArray(spec.schemes) && spec.schemes.length ? spec.schemes : ['https'];
      for (const sc of schemes) {
        out.push({ url: `${sc}://${spec.host}${spec.basePath || ''}`, description: '' });
      }
    }
    return out;
  }

  function inferInitialAuth(securitySchemes) {
    const state = {
      type: 'none', // none | bearer | basic | apikey
      bearerToken: '',
      basicUser: '',
      basicPass: '',
      apiKeyName: 'X-API-Key',
      apiKeyIn: 'header', // header | query
      apiKeyValue: '',
      customHeaders: [] // { key, value, enabled }
    };
    for (const scheme of Object.values(securitySchemes || {})) {
      if (!scheme || typeof scheme !== 'object') continue;
      if (scheme.type === 'apiKey' && scheme.name) {
        state.apiKeyName = scheme.name;
        state.apiKeyIn = scheme.in === 'query' ? 'query' : 'header';
        break;
      }
    }
    return state;
  }

  function applyAuthToRequest(auth, headers, queryPairs) {
    if (auth.type === 'bearer' && auth.bearerToken.trim()) {
      const tok = auth.bearerToken.trim();
      headers['Authorization'] = tok.toLowerCase().startsWith('bearer ') ? tok : `Bearer ${tok}`;
    } else if (auth.type === 'basic' && (auth.basicUser || auth.basicPass)) {
      const raw = `${auth.basicUser}:${auth.basicPass}`;
      try {
        headers['Authorization'] = `Basic ${btoa(unescape(encodeURIComponent(raw)))}`;
      } catch (_) {
        headers['Authorization'] = `Basic ${btoa(raw)}`;
      }
    } else if (auth.type === 'apikey' && auth.apiKeyName.trim() && auth.apiKeyValue.trim()) {
      if (auth.apiKeyIn === 'query') {
        queryPairs.push([auth.apiKeyName.trim(), auth.apiKeyValue.trim()]);
      } else {
        headers[auth.apiKeyName.trim()] = auth.apiKeyValue.trim();
      }
    }
    for (const h of auth.customHeaders) {
      if (h.enabled && h.key.trim()) {
        headers[h.key.trim()] = h.value;
      }
    }
  }

  function isAuthConfigured(auth) {
    if (auth.type === 'bearer' && auth.bearerToken.trim()) return true;
    if (auth.type === 'basic' && (auth.basicUser || auth.basicPass)) return true;
    if (auth.type === 'apikey' && auth.apiKeyName.trim() && auth.apiKeyValue.trim()) return true;
    if (auth.customHeaders.some(h => h.enabled && h.key.trim())) return true;
    return false;
  }

  function authSummaryLabel(auth) {
    const parts = [];
    if (auth.type === 'bearer' && auth.bearerToken.trim()) parts.push('Bearer');
    if (auth.type === 'basic' && (auth.basicUser || auth.basicPass)) parts.push('Basic');
    if (auth.type === 'apikey' && auth.apiKeyName.trim() && auth.apiKeyValue.trim()) parts.push(`Key: ${auth.apiKeyName}`);
    const extra = auth.customHeaders.filter(h => h.enabled && h.key.trim()).length;
    if (extra > 0) parts.push(`+${extra} hdr`);
    return parts.length ? `🔒 ${parts.join(' · ')}` : '🔓 Авторизация';
  }

  function buildCurlFromPrepared(method, url, headers, body) {
    const parts = [`curl -X ${method.toUpperCase()} "${url}"`];
    for (const [k, v] of Object.entries(headers)) {
      parts.push(`-H "${k}: ${v}"`);
    }
    if (body && body.trim() && method.toUpperCase() !== 'GET' && method.toUpperCase() !== 'HEAD') {
      parts.push(`-d '${body.replace(/'/g, "'\\''")}'`);
    }
    return parts.join(' \\\n  ');
  }

  const TOKEN_KEYS = [
    'access_token', 'accesstoken', 'token', 'jwt', 'id_token', 'idtoken',
    'auth_token', 'authtoken', 'bearer', 'api_key', 'apikey'
  ];

  function extractTokenFromResponse(resp) {
    if (!resp) return null;
    // 1. Check JSON body recursively (depth <= 4)
    if (resp.body && resp.body.trim()) {
      try {
        const parsed = JSON.parse(resp.body);
        const found = findTokenInObject(parsed, 0);
        if (found) return found;
      } catch (_) {}
    }
    // 2. Check response headers (Authorization, X-Auth-Token, X-Access-Token)
    if (resp.headers && typeof resp.headers === 'object') {
      for (const [k, v] of Object.entries(resp.headers)) {
        const lk = k.toLowerCase();
        if ((lk === 'authorization' || lk === 'x-auth-token' || lk === 'x-access-token') && typeof v === 'string' && v.trim().length >= 8) {
          const cleaned = v.trim().replace(/^bearer\s+/i, '');
          return { key: k, value: cleaned };
        }
      }
    }
    return null;
  }

  function findTokenInObject(obj, depth) {
    if (!obj || typeof obj !== 'object' || Array.isArray(obj) || depth > 4) return null;
    const entries = Object.entries(obj);
    for (const wanted of TOKEN_KEYS) {
      for (const [k, v] of entries) {
        if (k.toLowerCase() === wanted && typeof v === 'string' && v.trim().length >= 8) {
          return { key: k, value: v.trim() };
        }
      }
    }
    for (const [, v] of entries) {
      if (v && typeof v === 'object' && !Array.isArray(v)) {
        const nested = findTokenInObject(v, depth + 1);
        if (nested) return nested;
      }
    }
    return null;
  }

  function collectStringCandidates(obj, prefix = '', depth = 0, out = []) {
    if (!obj || typeof obj !== 'object' || Array.isArray(obj) || depth > 3 || out.length >= 12) return out;
    for (const [k, v] of Object.entries(obj)) {
      const path = prefix ? `${prefix}.${k}` : k;
      if (typeof v === 'string' && v.trim().length >= 8 && !v.startsWith('http://') && !v.startsWith('https://')) {
        out.push({ key: path, value: v.trim() });
      } else if (v && typeof v === 'object' && !Array.isArray(v)) {
        collectStringCandidates(v, path, depth + 1, out);
      }
      if (out.length >= 12) break;
    }
    return out;
  }

  function isLikelyAuthEndpoint(ep) {
    if (ep.method !== 'post' && ep.method !== 'put') return false;
    const hay = `${ep.path} ${ep.tag} ${ep.op.summary || ''} ${ep.op.operationId || ''}`.toLowerCase();
    return /\b(login|signin|sign-in|auth|token|oauth|session)\b/.test(hay) ||
      /\/(login|signin|sign-in|auth|token|oauth)\b/.test(ep.path.toLowerCase());
  }

  function receiveHttpResponse(resp) {
    if (!resp || !resp.requestId) return;
    const cb = pendingCallbacks.get(resp.requestId);
    if (cb) {
      pendingCallbacks.delete(resp.requestId);
      cb(resp);
    }
  }

  function renderSwagger(container, spec, onCopy, sendHttpRequest, cancelHttpRequest) {
    container.innerHTML = '';
    if (!spec || typeof spec !== 'object') {
      container.innerHTML = '<div class="empty-state">Некорректная спецификация OpenAPI / Swagger.</div>';
      return;
    }

    const info = spec.info || {};
    const versionBadge = spec.openapi ? `OpenAPI ${spec.openapi}` : (spec.swagger ? `Swagger ${spec.swagger}` : 'OpenAPI');
    const servers = getServers(spec);
    let activeBaseUrl = (servers[0] && servers[0].url) || 'http://localhost:8080';
    let activeMethod = 'ALL';
    let filterText = '';

    const endpoints = [];
    for (const [path, pathItem] of Object.entries(spec.paths || {})) {
      if (!pathItem || typeof pathItem !== 'object') continue;
      const sharedParams = Array.isArray(pathItem.parameters) ? pathItem.parameters : [];
      for (const method of HTTP_METHODS) {
        const op = pathItem[method];
        if (!op || typeof op !== 'object') continue;
        const tags = Array.isArray(op.tags) && op.tags.length ? op.tags : ['Default'];
        const mergedOp = Object.assign({}, op, {
          parameters: [...sharedParams, ...(Array.isArray(op.parameters) ? op.parameters : [])]
        });
        endpoints.push({ method, path, op: mergedOp, tag: tags[0], tags });
      }
    }

    const schemas = (spec.components && spec.components.schemas) || spec.definitions || {};
    const securitySchemes = (spec.components && spec.components.securitySchemes) || spec.securityDefinitions || {};
    const authState = inferInitialAuth(securitySchemes);
    const liveUrlUpdaters = new Set();
    const endpointCards = new Map();
    const authEndpoints = endpoints.filter(isLikelyAuthEndpoint);

    function applyExtractedToken(tokenInfo) {
      const lowerKey = tokenInfo.key.toLowerCase();
      if (lowerKey === 'api_key' || lowerKey === 'apikey') {
        authState.type = 'apikey';
        authState.apiKeyValue = tokenInfo.value;
      } else {
        authState.type = 'bearer';
        authState.bearerToken = tokenInfo.value;
      }
      updateAuthButton();
      if (!authPanel.hidden) renderAuthPanel();
      onCopy(tokenInfo.value, `Токен (${tokenInfo.key}) сохранён в авторизацию и скопирован`);
    }

    function jumpToEndpoint(ep) {
      const card = endpointCards.get(`${ep.method}:${ep.path}`);
      if (!card) return;
      const parentGroup = card.closest('details.sw-tag-group');
      if (parentGroup) parentGroup.open = true;
      card.open = true;
      card.scrollIntoView({ behavior: 'smooth', block: 'center' });
      card.classList.add('sw-ep-flash');
      setTimeout(() => card.classList.remove('sw-ep-flash'), 1200);
    }

    function notifyDomainChanged() {
      for (const fn of liveUrlUpdaters) fn();
    }

    const root = document.createElement('div');
    root.className = 'sw-root';

    // Header Card with Domain Switcher + Auth Panel
    const header = document.createElement('div');
    header.className = 'sw-header';
    header.innerHTML = `
      <div class="sw-header-top">
        <div>
          <h1 class="sw-title">${escapeHTML(info.title || 'API Specification')}</h1>
          ${info.description ? `<p class="sw-desc">${escapeHTML(info.description)}</p>` : ''}
        </div>
        <div class="sw-badges">
          <span class="sw-badge sw-badge-accent">${escapeHTML(versionBadge)}</span>
          ${info.version ? `<span class="sw-badge">v${escapeHTML(info.version)}</span>` : ''}
          <span class="sw-badge">${endpoints.length} endpoints</span>
          <button class="sw-auth-toggle" type="button"></button>
        </div>
      </div>
      <div class="sw-domain-bar">
        <span class="sw-label">Домен / Base URL</span>
        ${servers.length ? `
          <select class="sw-server-select" title="Выбрать сервер из спецификации">
            ${servers.map(s => `<option value="${escapeHTML(s.url)}">${escapeHTML(s.url)}${s.description ? ' — ' + escapeHTML(s.description) : ''}</option>`).join('')}
            <option value="__custom__">Свой URL…</option>
          </select>` : ''}
        <input class="sw-domain-input" type="url" value="${escapeHTML(activeBaseUrl)}" placeholder="https://api.example.com" spellcheck="false" />
      </div>
      <div class="sw-auth-panel" hidden></div>
    `;

    const authToggleBtn = header.querySelector('.sw-auth-toggle');
    const authPanel = header.querySelector('.sw-auth-panel');
    const serverSel = header.querySelector('.sw-server-select');
    const domainInput = header.querySelector('.sw-domain-input');

    function updateAuthButton() {
      const configured = isAuthConfigured(authState);
      authToggleBtn.textContent = authSummaryLabel(authState);
      authToggleBtn.classList.toggle('is-active', configured);
    }

    function renderAuthPanel() {
      const selectedAuthEp = authEndpoints[0] || null;
      let quickLoginSchema = null;
      if (selectedAuthEp) {
        if (selectedAuthEp.op.requestBody && selectedAuthEp.op.requestBody.content) {
          const first = Object.values(selectedAuthEp.op.requestBody.content)[0];
          if (first) quickLoginSchema = first.schema;
        } else {
          const bp = (selectedAuthEp.op.parameters || []).find(p => p.in === 'body' && p.schema);
          if (bp) quickLoginSchema = bp.schema;
        }
      }
      const defaultLoginBody = quickLoginSchema ? JSON.stringify(generateExample(spec, quickLoginSchema), null, 2) : '{\n  "username": "",\n  "password": ""\n}';

      authPanel.innerHTML = `
        <div class="sw-auth-grid">
          ${authEndpoints.length ? `
            <div class="sw-auth-row sw-quick-login">
              <div class="sw-section-head">
                <span class="sw-label">Быстрый вход через роут из спеки</span>
                <button type="button" class="sw-mini-btn sw-jump-auth-ep">Перейти к роуту</button>
              </div>
              <div class="sw-auth-pair">
                <select class="sw-server-select sw-login-ep-select">
                  ${authEndpoints.map((ep, i) => `<option value="${i}">${ep.method.toUpperCase()} ${escapeHTML(ep.path)}</option>`).join('')}
                </select>
                <button type="button" class="sw-send-btn sw-quick-login-btn">🔑 Войти и сохранить токен</button>
              </div>
              <textarea class="sw-body-editor sw-login-body" rows="4" spellcheck="false">${escapeHTML(defaultLoginBody)}</textarea>
              <div class="sw-quick-login-status sw-muted" hidden></div>
            </div>` : ''}
          <div class="sw-auth-row">
            <span class="sw-label">Тип</span>
            <div class="sw-auth-types">
              ${[['none','Без авторизации'],['bearer','Bearer Token'],['basic','Basic Auth'],['apikey','API Key']].map(([k, label]) =>
                `<button type="button" class="sw-pill ${authState.type === k ? 'active' : ''}" data-auth-type="${k}">${label}</button>`
              ).join('')}
            </div>
          </div>
          ${authState.type === 'bearer' ? `
            <div class="sw-auth-row">
              <span class="sw-label">Token</span>
              <input class="sw-input sw-auth-bearer" type="password" value="${escapeHTML(authState.bearerToken)}" placeholder="eyJhbGciOiJIUzI1NiIs..." spellcheck="false" />
            </div>` : ''}
          ${authState.type === 'basic' ? `
            <div class="sw-auth-row">
              <span class="sw-label">Логин / Пароль</span>
              <div class="sw-auth-pair">
                <input class="sw-input sw-auth-user" type="text" value="${escapeHTML(authState.basicUser)}" placeholder="username" spellcheck="false" />
                <input class="sw-input sw-auth-pass" type="password" value="${escapeHTML(authState.basicPass)}" placeholder="password" spellcheck="false" />
              </div>
            </div>` : ''}
          ${authState.type === 'apikey' ? `
            <div class="sw-auth-row">
              <span class="sw-label">API Key</span>
              <div class="sw-auth-triple">
                <select class="sw-server-select sw-auth-key-in">
                  <option value="header" ${authState.apiKeyIn === 'header' ? 'selected' : ''}>Header</option>
                  <option value="query" ${authState.apiKeyIn === 'query' ? 'selected' : ''}>Query</option>
                </select>
                <input class="sw-input sw-auth-key-name" type="text" value="${escapeHTML(authState.apiKeyName)}" placeholder="X-API-Key" spellcheck="false" />
                <input class="sw-input sw-auth-key-val" type="password" value="${escapeHTML(authState.apiKeyValue)}" placeholder="value" spellcheck="false" />
              </div>
            </div>` : ''}
          <div class="sw-auth-row sw-auth-custom-block">
            <div class="sw-section-head">
              <span class="sw-label">Дополнительные заголовки</span>
              <button type="button" class="sw-mini-btn sw-add-hdr">+ Заголовок</button>
            </div>
            <div class="sw-custom-hdrs"></div>
          </div>
        </div>
      `;

      const loginSel = authPanel.querySelector('.sw-login-ep-select');
      const loginBodyEl = authPanel.querySelector('.sw-login-body');
      const loginBtn = authPanel.querySelector('.sw-quick-login-btn');
      const loginStatus = authPanel.querySelector('.sw-quick-login-status');
      const jumpAuthBtn = authPanel.querySelector('.sw-jump-auth-ep');
      if (loginSel && loginBodyEl && loginBtn) {
        const updateLoginExample = () => {
          const ep = authEndpoints[Number(loginSel.value)];
          if (!ep) return;
          let sc = null;
          if (ep.op.requestBody && ep.op.requestBody.content) {
            const first = Object.values(ep.op.requestBody.content)[0];
            if (first) sc = first.schema;
          } else {
            const bp = (ep.op.parameters || []).find(p => p.in === 'body' && p.schema);
            if (bp) sc = bp.schema;
          }
          loginBodyEl.value = sc ? JSON.stringify(generateExample(spec, sc), null, 2) : '{\n  "username": "",\n  "password": ""\n}';
        };
        loginSel.addEventListener('change', updateLoginExample);
        if (jumpAuthBtn) {
          jumpAuthBtn.addEventListener('click', () => {
            const ep = authEndpoints[Number(loginSel.value)];
            if (ep) jumpToEndpoint(ep);
          });
        }
        loginBtn.addEventListener('click', () => {
          const ep = authEndpoints[Number(loginSel.value)];
          if (!ep) return;
          const base = (activeBaseUrl || '').replace(/\/+$/, '');
          const requestId = `req-${reqSeq++}`;
          loginBtn.disabled = true;
          loginStatus.hidden = false;
          loginStatus.textContent = `Отправляю ${ep.method.toUpperCase()} ${base + ep.path}…`;
          pendingCallbacks.set(requestId, (resp) => {
            loginBtn.disabled = false;
            const tok = extractTokenFromResponse(resp);
            if (tok) {
              applyExtractedToken(tok);
              loginStatus.textContent = `✓ HTTP ${resp.statusCode} · Токен (${tok.key}) автоматически сохранён в Bearer!`;
            } else if (resp.error) {
              loginStatus.textContent = `Ошибка: ${resp.error}`;
            } else {
              loginStatus.textContent = `HTTP ${resp.statusCode}: токен не найден автоматически. Откройте роут ниже, чтобы выбрать поле вручную.`;
            }
          });
          sendHttpRequest({
            requestId,
            method: ep.method.toUpperCase(),
            url: base + ep.path,
            headers: { 'Content-Type': 'application/json' },
            body: loginBodyEl.value
          });
        });
      }
      authPanel.querySelectorAll('[data-auth-type]').forEach(btn => {
        btn.addEventListener('click', () => {
          authState.type = btn.getAttribute('data-auth-type');
          renderAuthPanel();
          updateAuthButton();
        });
      });
      const bearerEl = authPanel.querySelector('.sw-auth-bearer');
      if (bearerEl) bearerEl.addEventListener('input', () => { authState.bearerToken = bearerEl.value; updateAuthButton(); });
      const userEl = authPanel.querySelector('.sw-auth-user');
      if (userEl) userEl.addEventListener('input', () => { authState.basicUser = userEl.value; updateAuthButton(); });
      const passEl = authPanel.querySelector('.sw-auth-pass');
      if (passEl) passEl.addEventListener('input', () => { authState.basicPass = passEl.value; updateAuthButton(); });
      const keyInEl = authPanel.querySelector('.sw-auth-key-in');
      if (keyInEl) keyInEl.addEventListener('change', () => { authState.apiKeyIn = keyInEl.value; updateAuthButton(); });
      const keyNameEl = authPanel.querySelector('.sw-auth-key-name');
      if (keyNameEl) keyNameEl.addEventListener('input', () => { authState.apiKeyName = keyNameEl.value; updateAuthButton(); });
      const keyValEl = authPanel.querySelector('.sw-auth-key-val');
      if (keyValEl) keyValEl.addEventListener('input', () => { authState.apiKeyValue = keyValEl.value; updateAuthButton(); });

      const hdrList = authPanel.querySelector('.sw-custom-hdrs');
      function renderCustomHeaders() {
        hdrList.innerHTML = '';
        authState.customHeaders.forEach((h, idx) => {
          const row = document.createElement('div');
          row.className = 'sw-hdr-row';
          row.innerHTML = `
            <input type="checkbox" ${h.enabled ? 'checked' : ''} />
            <input class="sw-input" type="text" value="${escapeHTML(h.key)}" placeholder="X-Custom-Header" spellcheck="false" />
            <input class="sw-input" type="text" value="${escapeHTML(h.value)}" placeholder="value" spellcheck="false" />
            <button type="button" class="sw-mini-btn">✕</button>
          `;
          const [chk, kIn, vIn, delBtn] = row.children;
          chk.addEventListener('change', () => { h.enabled = chk.checked; updateAuthButton(); });
          kIn.addEventListener('input', () => { h.key = kIn.value; updateAuthButton(); });
          vIn.addEventListener('input', () => { h.value = vIn.value; updateAuthButton(); });
          delBtn.addEventListener('click', () => { authState.customHeaders.splice(idx, 1); renderCustomHeaders(); updateAuthButton(); });
          hdrList.appendChild(row);
        });
      }
      renderCustomHeaders();
      authPanel.querySelector('.sw-add-hdr').addEventListener('click', () => {
        authState.customHeaders.push({ key: '', value: '', enabled: true });
        renderCustomHeaders();
      });
    }

    updateAuthButton();
    authToggleBtn.addEventListener('click', () => {
      authPanel.hidden = !authPanel.hidden;
      if (!authPanel.hidden) renderAuthPanel();
    });

    if (serverSel) {
      serverSel.addEventListener('change', () => {
        if (serverSel.value !== '__custom__') {
          activeBaseUrl = serverSel.value;
          domainInput.value = activeBaseUrl;
          notifyDomainChanged();
        } else {
          domainInput.focus();
          domainInput.select();
        }
      });
    }
    domainInput.addEventListener('input', () => {
      activeBaseUrl = domainInput.value.trim();
      if (serverSel) {
        const match = servers.some(s => s.url === activeBaseUrl);
        serverSel.value = match ? activeBaseUrl : '__custom__';
      }
      notifyDomainChanged();
    });

    root.appendChild(header);

    // Filter Bar
    const filterBar = document.createElement('div');
    filterBar.className = 'sw-filter-bar';
    const methodsRow = document.createElement('div');
    methodsRow.className = 'sw-method-pills';
    const methodCounts = { ALL: endpoints.length };
    for (const ep of endpoints) {
      const m = ep.method.toUpperCase();
      methodCounts[m] = (methodCounts[m] || 0) + 1;
    }
    for (const m of ['ALL', 'GET', 'POST', 'PUT', 'PATCH', 'DELETE']) {
      if (m !== 'ALL' && !methodCounts[m]) continue;
      const btn = document.createElement('button');
      btn.className = `sw-pill ${m === 'ALL' ? 'active' : ''}`;
      btn.textContent = `${m} (${methodCounts[m] || 0})`;
      btn.addEventListener('click', () => {
        activeMethod = m;
        methodsRow.querySelectorAll('.sw-pill').forEach(p => p.classList.remove('active'));
        btn.classList.add('active');
        renderList();
      });
      methodsRow.appendChild(btn);
    }
    const filterInput = document.createElement('input');
    filterInput.type = 'search';
    filterInput.className = 'sw-filter-input';
    filterInput.placeholder = 'Фильтр по пути, тегу или описанию…';
    filterInput.addEventListener('input', () => {
      filterText = filterInput.value.trim().toLowerCase();
      renderList();
    });
    filterBar.appendChild(methodsRow);
    filterBar.appendChild(filterInput);
    root.appendChild(filterBar);

    const listHost = document.createElement('div');
    listHost.className = 'sw-endpoints-host';
    root.appendChild(listHost);

    function renderEndpointCard(ep) {
      const card = document.createElement('details');
      card.className = `sw-ep sw-ep-${ep.method}`;
      const deprecated = ep.op.deprecated ? '<span class="sw-deprecated">deprecated</span>' : '';
      const summary = document.createElement('summary');
      summary.className = 'sw-ep-summary';
      summary.innerHTML = `
        <span class="sw-method sw-m-${ep.method}">${ep.method.toUpperCase()}</span>
        <code class="sw-path ${ep.op.deprecated ? 'is-deprecated' : ''}">${escapeHTML(ep.path)}</code>
        ${deprecated}
        <span class="sw-ep-title">${escapeHTML(ep.op.summary || ep.op.operationId || '')}</span>
      `;
      card.appendChild(summary);

      const body = document.createElement('div');
      body.className = 'sw-ep-body';

      const params = (ep.op.parameters || [])
        .map(p => p.$ref ? (resolveRef(spec, p.$ref) || p) : p)
        .filter(p => p.in !== 'body');

      // Request body schema & default example
      let reqSchema = null;
      let reqMedia = 'application/json';
      if (ep.op.requestBody && ep.op.requestBody.content) {
        const entries = Object.entries(ep.op.requestBody.content);
        if (entries.length) {
          reqMedia = entries[0][0];
          reqSchema = entries[0][1].schema;
        }
      } else {
        const bodyParam = (ep.op.parameters || []).find(p => p.in === 'body' && p.schema);
        if (bodyParam) reqSchema = bodyParam.schema;
      }
      const defaultBodyText = reqSchema ? JSON.stringify(generateExample(spec, reqSchema), null, 2) : '';

      // Per-endpoint editable state
      const paramValues = params.map(p => ({
        param: p,
        enabled: Boolean(p.required || p.in === 'path'),
        value: String(p.example ?? (p.schema && p.schema.example) ?? p.default ?? (p.schema && p.schema.default) ?? '')
      }));
      let bodyDraft = defaultBodyText;
      let inFlightId = null;

      function prepareRequest() {
        const base = (activeBaseUrl || '').replace(/\/+$/, '');
        let resolvedPath = ep.path;
        const headers = {};
        const queryPairs = [];

        for (const item of paramValues) {
          const p = item.param;
          if (p.in === 'path') {
            const val = item.value.trim() || `{${p.name}}`;
            resolvedPath = resolvedPath.replace(`{${p.name}}`, encodeURIComponent(val));
          } else if (item.enabled && p.name) {
            if (p.in === 'query') queryPairs.push([p.name, item.value]);
            else if (p.in === 'header') headers[p.name] = item.value;
          }
        }
        applyAuthToRequest(authState, headers, queryPairs);
        if (reqSchema && !headers['Content-Type']) {
          headers['Content-Type'] = reqMedia;
        }
        let fullUrl = base + resolvedPath;
        if (queryPairs.length) {
          const qs = queryPairs.map(([k, v]) => `${encodeURIComponent(k)}=${encodeURIComponent(v)}`).join('&');
          fullUrl += (fullUrl.includes('?') ? '&' : '?') + qs;
        }
        const sendBody = (ep.method !== 'get' && ep.method !== 'head') ? bodyDraft : null;
        return { method: ep.method.toUpperCase(), url: fullUrl, headers, body: sendBody };
      }

      // Live URL + Execute Bar
      const runBar = document.createElement('div');
      runBar.className = 'sw-run-bar';
      runBar.innerHTML = `
        <code class="sw-live-url"></code>
        <button type="button" class="sw-send-btn">Отправить</button>
        <button type="button" class="sw-mini-btn sw-curl-btn">Copy cURL</button>
      `;
      const liveUrlEl = runBar.querySelector('.sw-live-url');
      const sendBtn = runBar.querySelector('.sw-send-btn');
      const curlBtn = runBar.querySelector('.sw-curl-btn');

      function updateLiveUrl() {
        liveUrlEl.textContent = prepareRequest().url;
      }
      updateLiveUrl();
      liveUrlUpdaters.add(updateLiveUrl);

      curlBtn.addEventListener('click', () => {
        const req = prepareRequest();
        onCopy(buildCurlFromPrepared(req.method, req.url, req.headers, req.body), 'cURL скопирован');
      });

      body.appendChild(runBar);

      if (ep.op.description) {
        const desc = document.createElement('p');
        desc.className = 'sw-ep-desc';
        desc.textContent = ep.op.description;
        body.appendChild(desc);
      }

      // Editable Parameters Table
      if (params.length) {
        const sec = document.createElement('div');
        sec.className = 'sw-section';
        sec.innerHTML = `<div class="sw-section-title">Parameters</div>`;
        const table = document.createElement('table');
        table.className = 'sw-table';
        table.innerHTML = `<thead><tr><th style="width:28px"></th><th>Name</th><th>In</th><th>Type</th><th>Value</th></tr></thead>`;
        const tbody = document.createElement('tbody');
        for (const item of paramValues) {
          const p = item.param;
          const tr = document.createElement('tr');
          const isPath = p.in === 'path';
          tr.innerHTML = `
            <td><input type="checkbox" ${item.enabled ? 'checked' : ''} ${isPath ? 'disabled' : ''} /></td>
            <td><code>${escapeHTML(p.name || '')}</code>${p.required ? '<span class="sw-req">*</span>' : ''}${p.description ? `<div class="sw-prop-desc">${escapeHTML(p.description)}</div>` : ''}</td>
            <td><span class="sw-in">${escapeHTML(p.in || '')}</span></td>
            <td><span class="sw-type">${escapeHTML(schemaTypeLabel(p.schema || p))}</span></td>
            <td><input class="sw-input sw-param-input" type="text" value="${escapeHTML(item.value)}" placeholder="${escapeHTML(p.name || '')}" spellcheck="false" /></td>
          `;
          const chk = tr.querySelector('input[type="checkbox"]');
          const valIn = tr.querySelector('.sw-param-input');
          chk.addEventListener('change', () => { item.enabled = chk.checked; updateLiveUrl(); });
          valIn.addEventListener('input', () => {
            item.value = valIn.value;
            if (!isPath && valIn.value.length > 0 && !item.enabled) {
              item.enabled = true;
              chk.checked = true;
            }
            updateLiveUrl();
          });
          tbody.appendChild(tr);
        }
        table.appendChild(tbody);
        sec.appendChild(table);
        body.appendChild(sec);
      }

      // Editable Request Body
      if (reqSchema || (ep.method !== 'get' && ep.method !== 'head' && ep.method !== 'delete')) {
        const sec = document.createElement('div');
        sec.className = 'sw-section';
        sec.innerHTML = `
          <div class="sw-section-head">
            <span class="sw-section-title">Request Body <span class="sw-muted">${escapeHTML(reqMedia)}</span></span>
            <div style="display:flex;gap:6px">
              <button type="button" class="sw-mini-btn sw-fmt-body">Format JSON</button>
              ${defaultBodyText ? '<button type="button" class="sw-mini-btn sw-reset-body">Сброс</button>' : ''}
            </div>
          </div>
          <div class="${reqSchema ? 'sw-split' : ''}">
            ${reqSchema ? `<div class="sw-split-col">${renderSchemaProperties(spec, reqSchema)}</div>` : ''}
            <textarea class="sw-body-editor" rows="7" placeholder="{ }" spellcheck="false">${escapeHTML(bodyDraft)}</textarea>
          </div>
        `;
        const editor = sec.querySelector('.sw-body-editor');
        editor.addEventListener('input', () => { bodyDraft = editor.value; });
        sec.querySelector('.sw-fmt-body').addEventListener('click', () => {
          try {
            const parsed = JSON.parse(editor.value);
            editor.value = JSON.stringify(parsed, null, 2);
            bodyDraft = editor.value;
          } catch (_) {}
        });
        const resetBtn = sec.querySelector('.sw-reset-body');
        if (resetBtn) {
          resetBtn.addEventListener('click', () => {
            editor.value = defaultBodyText;
            bodyDraft = defaultBodyText;
          });
        }
        body.appendChild(sec);
      }

      // Live Response Container
      const responseHost = document.createElement('div');
      responseHost.className = 'sw-live-resp';
      responseHost.hidden = true;
      body.appendChild(responseHost);

      function renderLiveResponse(resp) {
        responseHost.hidden = false;
        const statusClass = resp.error ? 'err' : (resp.ok ? 'ok' : (resp.statusCode >= 500 ? 'err' : 'warn'));
        const statusLabel = resp.error ? 'ERROR' : `${resp.statusCode || '—'} ${resp.statusText || ''}`;
        let formattedBody = resp.body || '';
        let isJSON = false;
        if (formattedBody.trim()) {
          try {
            formattedBody = JSON.stringify(JSON.parse(formattedBody), null, 2);
            isJSON = true;
          } catch (_) {}
        }
        const headerEntries = Object.entries(resp.headers || {}).sort((a, b) => a[0].localeCompare(b[0]));
        const detectedToken = extractTokenFromResponse(resp);
        let manualCandidates = [];
        if (!detectedToken && isJSON) {
          try { manualCandidates = collectStringCandidates(JSON.parse(resp.body)); } catch (_) {}
        }

        responseHost.innerHTML = `
          <div class="sw-live-resp-head">
            <span class="sw-status sw-status-${statusClass}">${escapeHTML(statusLabel)}</span>
            <span class="sw-muted">${resp.elapsedMs} мс · ${formatBytes(resp.byteCount || 0)}</span>
            ${detectedToken ? `<button type="button" class="sw-token-save-btn">🔑 Сохранить токен (${escapeHTML(detectedToken.key)})</button>` : ''}
            ${!detectedToken && manualCandidates.length ? `
              <select class="sw-server-select sw-manual-token-select" title="Выбрать поле из ответа как Bearer-токен">
                <option value="">🔑 Взять поле как токен…</option>
                ${manualCandidates.map((c, i) => `<option value="${i}">${escapeHTML(c.key)}</option>`).join('')}
              </select>` : ''}
            <div class="sw-resp-tabs">
              <button type="button" class="sw-mini-btn active" data-tab="body">Body</button>
              <button type="button" class="sw-mini-btn" data-tab="headers">Headers (${headerEntries.length})</button>
            </div>
            ${formattedBody ? '<button type="button" class="sw-mini-btn sw-copy-live">Copy</button>' : ''}
          </div>
          ${resp.error ? `<div class="sw-resp-error">${escapeHTML(resp.error)}</div>` : ''}
          <div class="sw-tab-body">
            <pre class="sw-code sw-live-code">${isJSON ? highlightJSON(formattedBody) : escapeHTML(formattedBody || '<Пустой ответ>')}</pre>
          </div>
          <div class="sw-tab-headers" hidden>
            <table class="sw-table">
              <tbody>${headerEntries.map(([k, v]) => `<tr><td><code>${escapeHTML(k)}</code></td><td><code>${escapeHTML(v)}</code></td></tr>`).join('')}</tbody>
            </table>
          </div>
        `;
        const tabBody = responseHost.querySelector('.sw-tab-body');
        const tabHeaders = responseHost.querySelector('.sw-tab-headers');
        responseHost.querySelectorAll('[data-tab]').forEach(btn => {
          btn.addEventListener('click', () => {
            responseHost.querySelectorAll('[data-tab]').forEach(b => b.classList.remove('active'));
            btn.classList.add('active');
            const isBody = btn.getAttribute('data-tab') === 'body';
            tabBody.hidden = !isBody;
            tabHeaders.hidden = isBody;
          });
        });
        const copyLive = responseHost.querySelector('.sw-copy-live');
        if (copyLive) copyLive.addEventListener('click', () => onCopy(formattedBody, 'Ответ скопирован'));
        const saveTokBtn = responseHost.querySelector('.sw-token-save-btn');
        if (saveTokBtn && detectedToken) {
          saveTokBtn.addEventListener('click', () => {
            applyExtractedToken(detectedToken);
            saveTokBtn.textContent = '✓ Токен сохранён';
            saveTokBtn.classList.add('is-saved');
          });
        }
        const manualSel = responseHost.querySelector('.sw-manual-token-select');
        if (manualSel) {
          manualSel.addEventListener('change', () => {
            const idx = manualSel.value === '' ? -1 : Number(manualSel.value);
            if (idx >= 0 && manualCandidates[idx]) {
              applyExtractedToken(manualCandidates[idx]);
              manualSel.value = '';
            }
          });
        }
      }

      sendBtn.addEventListener('click', () => {
        if (inFlightId) {
          cancelHttpRequest(inFlightId);
          pendingCallbacks.delete(inFlightId);
          inFlightId = null;
          sendBtn.textContent = 'Отправить';
          sendBtn.classList.remove('is-cancel');
          return;
        }
        const req = prepareRequest();
        const requestId = `req-${reqSeq++}`;
        inFlightId = requestId;
        sendBtn.textContent = 'Отменить…';
        sendBtn.classList.add('is-cancel');
        pendingCallbacks.set(requestId, (resp) => {
          inFlightId = null;
          sendBtn.textContent = 'Отправить';
          sendBtn.classList.remove('is-cancel');
          renderLiveResponse(resp);
        });
        sendHttpRequest({ requestId, method: req.method, url: req.url, headers: req.headers, body: req.body });
      });

      // Spec Responses documentation
      const respEntries = Object.entries(ep.op.responses || {});
      if (respEntries.length) {
        const sec = document.createElement('div');
        sec.className = 'sw-section';
        sec.innerHTML = `<div class="sw-section-title">Responses (схема)</div>`;
        for (const [code, rawResp] of respEntries) {
          const resp = rawResp && rawResp.$ref ? (resolveRef(spec, rawResp.$ref) || rawResp) : rawResp;
          const respEl = document.createElement('div');
          respEl.className = 'sw-resp';
          const statusClass = code.startsWith('2') ? 'ok' : (code.startsWith('4') ? 'warn' : (code.startsWith('5') ? 'err' : 'info'));
          let respSchema = resp && resp.schema;
          if (!respSchema && resp && resp.content) {
            const first = Object.values(resp.content)[0];
            if (first) respSchema = first.schema;
          }
          const ex = respSchema ? JSON.stringify(generateExample(spec, respSchema), null, 2) : null;
          respEl.innerHTML = `
            <div class="sw-resp-head">
              <span class="sw-status sw-status-${statusClass}">${escapeHTML(code)}</span>
              <span class="sw-resp-desc">${escapeHTML((resp && resp.description) || '')}</span>
              ${ex ? '<button type="button" class="sw-mini-btn sw-copy-resp">Copy JSON</button>' : ''}
            </div>
            ${respSchema ? `<div class="sw-split">
              <div class="sw-split-col">${renderSchemaProperties(spec, respSchema)}</div>
              <pre class="sw-code">${escapeHTML(ex)}</pre>
            </div>` : ''}`;
          const copyBtn = respEl.querySelector('.sw-copy-resp');
          if (copyBtn && ex) copyBtn.addEventListener('click', () => onCopy(ex, `Ответ ${code} скопирован`));
          sec.appendChild(respEl);
        }
        body.appendChild(sec);
      }

      card.appendChild(body);
      endpointCards.set(`${ep.method}:${ep.path}`, card);
      return card;
    }

    function renderList() {
      listHost.innerHTML = '';
      liveUrlUpdaters.clear();
      endpointCards.clear();
      const filtered = endpoints.filter(ep => {
        if (activeMethod !== 'ALL' && ep.method.toUpperCase() !== activeMethod) return false;
        if (!filterText) return true;
        const hay = `${ep.method} ${ep.path} ${ep.tag} ${ep.op.summary || ''} ${ep.op.description || ''} ${ep.op.operationId || ''}`.toLowerCase();
        return hay.includes(filterText);
      });

      if (!filtered.length) {
        listHost.innerHTML = '<div class="empty-state">Нет endpoints по текущему фильтру.</div>';
        return;
      }

      const byTag = new Map();
      for (const ep of filtered) {
        if (!byTag.has(ep.tag)) byTag.set(ep.tag, []);
        byTag.get(ep.tag).push(ep);
      }

      for (const [tag, items] of byTag.entries()) {
        const group = document.createElement('details');
        group.className = 'sw-tag-group';
        group.open = true;
        const tagMeta = Array.isArray(spec.tags) ? spec.tags.find(t => t.name === tag) : null;
        const sum = document.createElement('summary');
        sum.className = 'sw-tag-header';
        sum.innerHTML = `
          <span class="sw-tag-name">${escapeHTML(tag)}</span>
          ${tagMeta && tagMeta.description ? `<span class="sw-tag-desc">${escapeHTML(tagMeta.description)}</span>` : ''}
          <span class="sw-tag-count">${items.length}</span>
        `;
        group.appendChild(sum);
        const list = document.createElement('div');
        list.className = 'sw-tag-list';
        for (const ep of items) list.appendChild(renderEndpointCard(ep));
        group.appendChild(list);
        listHost.appendChild(group);
      }
    }

    renderList();

    const schemaEntries = Object.entries(schemas);
    if (schemaEntries.length) {
      const modelsSection = document.createElement('details');
      modelsSection.className = 'sw-models';
      modelsSection.innerHTML = `<summary class="sw-tag-header"><span class="sw-tag-name">Schemas / Models</span><span class="sw-tag-count">${schemaEntries.length}</span></summary>`;
      const modelsBody = document.createElement('div');
      modelsBody.className = 'sw-models-list';
      for (const [name, schema] of schemaEntries) {
        const item = document.createElement('details');
        item.className = 'sw-model-card';
        const ex = JSON.stringify(generateExample(spec, schema), null, 2);
        item.innerHTML = `
          <summary class="sw-model-head"><code>${escapeHTML(name)}</code><span class="sw-type">${escapeHTML(schemaTypeLabel(schema))}</span></summary>
          <div class="sw-model-body">
            <div class="sw-split">
              <div class="sw-split-col">${renderSchemaProperties(spec, schema)}</div>
              <pre class="sw-code">${escapeHTML(ex)}</pre>
            </div>
          </div>`;
        modelsBody.appendChild(item);
      }
      modelsSection.appendChild(modelsBody);
      root.appendChild(modelsSection);
    }

    container.appendChild(root);
  }

  global.NoolSwagger = { renderSwagger, receiveHttpResponse };
})(window);
