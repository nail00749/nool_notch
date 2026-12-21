// Lightweight offline parsers for YAML (OpenAPI-ready), TOML, CSV/TSV, and XML -> JS object.
(function (global) {
  'use strict';

  function parseScalar(raw) {
    const s = raw.trim();
    if (s === '' || s === 'null' || s === '~' || s === 'Null' || s === 'NULL') return null;
    if (s === 'true' || s === 'True' || s === 'TRUE') return true;
    if (s === 'false' || s === 'False' || s === 'FALSE') return false;
    if ((s.startsWith('"') && s.endsWith('"') && s.length >= 2)) {
      try { return JSON.parse(s); } catch (_) { return s.slice(1, -1); }
    }
    if ((s.startsWith("'") && s.endsWith("'") && s.length >= 2)) {
      return s.slice(1, -1).replace(/''/g, "'");
    }
    if (/^[+-]?(?:0|[1-9]\d*)$/.test(s)) {
      const n = Number(s);
      if (Number.isSafeInteger(n)) return n;
    }
    if (/^[+-]?(?:\d+\.\d*|\.\d+)(?:[eE][+-]?\d+)?$/.test(s)) {
      const n = Number(s);
      if (!Number.isNaN(n)) return n;
    }
    if (s.startsWith('[') && s.endsWith(']')) {
      return parseFlowArray(s);
    }
    if (s.startsWith('{') && s.endsWith('}')) {
      return parseFlowObject(s);
    }
    return s;
  }

  function splitFlow(inner) {
    const items = [];
    let cur = '';
    let depth = 0;
    let quote = null;
    for (let i = 0; i < inner.length; i++) {
      const ch = inner[i];
      if (quote) {
        cur += ch;
        if (ch === '\\' && quote === '"' && i + 1 < inner.length) {
          cur += inner[++i];
        } else if (ch === quote) {
          quote = null;
        }
        continue;
      }
      if (ch === '"' || ch === "'") { quote = ch; cur += ch; continue; }
      if (ch === '[' || ch === '{') { depth++; cur += ch; continue; }
      if (ch === ']' || ch === '}') { depth--; cur += ch; continue; }
      if (ch === ',' && depth === 0) {
        items.push(cur.trim());
        cur = '';
        continue;
      }
      cur += ch;
    }
    if (cur.trim() !== '') items.push(cur.trim());
    return items;
  }

  function parseFlowArray(text) {
    const inner = text.slice(1, -1).trim();
    if (!inner) return [];
    return splitFlow(inner).map(parseScalar);
  }

  function parseFlowObject(text) {
    const inner = text.slice(1, -1).trim();
    if (!inner) return {};
    const obj = {};
    for (const part of splitFlow(inner)) {
      const idx = findUnquotedColon(part);
      if (idx === -1) continue;
      const k = stripQuotes(part.slice(0, idx).trim());
      const v = parseScalar(part.slice(idx + 1));
      obj[k] = v;
    }
    return obj;
  }

  function stripQuotes(s) {
    if ((s.startsWith('"') && s.endsWith('"')) || (s.startsWith("'") && s.endsWith("'"))) {
      return s.slice(1, -1);
    }
    return s;
  }

  function stripComment(line) {
    let quote = null;
    for (let i = 0; i < line.length; i++) {
      const ch = line[i];
      if (quote) {
        if (ch === '\\' && quote === '"') { i++; continue; }
        if (ch === quote) quote = null;
      } else {
        if (ch === '"' || ch === "'") quote = ch;
        else if (ch === '#' && (i === 0 || /\s/.test(line[i - 1]))) {
          return line.slice(0, i).replace(/\s+$/, '');
        }
      }
    }
    return line.replace(/\s+$/, '');
  }

  function findUnquotedColon(str) {
    let quote = null;
    let depth = 0;
    for (let i = 0; i < str.length; i++) {
      const ch = str[i];
      if (quote) {
        if (ch === '\\' && quote === '"') { i++; continue; }
        if (ch === quote) quote = null;
      } else {
        if (ch === '"' || ch === "'") quote = ch;
        else if (ch === '[' || ch === '{') depth++;
        else if (ch === ']' || ch === '}') depth--;
        else if (ch === ':' && depth === 0) {
          if (i + 1 === str.length || /\s/.test(str[i + 1])) return i;
        }
      }
    }
    return -1;
  }

  function parseYAML(input) {
    const rawLines = input.replace(/\r\n/g, '\n').replace(/\r/g, '\n').split('\n');
    const lines = [];
    for (let i = 0; i < rawLines.length; i++) {
      const cleaned = stripComment(rawLines[i]);
      const trimmed = cleaned.trim();
      if (!trimmed || trimmed === '---' || trimmed === '...') continue;
      const indent = cleaned.length - cleaned.trimStart().length;
      lines.push({ indent, text: trimmed, raw: rawLines[i] });
    }
    if (!lines.length) return null;

    let pos = 0;
    const anchors = Object.create(null);

    function readBlockScalar(parentIndent, indicator) {
      const folded = indicator.startsWith('>');
      const chomp = indicator.endsWith('-') ? 'strip' : (indicator.endsWith('+') ? 'keep' : 'clip');
      const collected = [];
      let blockIndent = null;
      while (pos < lines.length) {
        const rawLine = lines[pos].raw;
        const lineIndent = rawLine.length - rawLine.trimStart().length;
        if (lineIndent <= parentIndent && rawLine.trim() !== '') break;
        if (blockIndent === null && rawLine.trim() !== '') blockIndent = lineIndent;
        collected.push(blockIndent !== null ? rawLine.slice(blockIndent) : '');
        pos++;
      }
      let out = folded ? collected.join(' ') : collected.join('\n');
      if (chomp === 'strip') out = out.replace(/\n+$/, '');
      return out;
    }

    function parseNode(minIndent) {
      if (pos >= lines.length) return null;
      const line = lines[pos];
      if (line.text.startsWith('- ') || line.text === '-') {
        return parseSequence(line.indent);
      }
      if (findUnquotedColon(line.text) !== -1) {
        return parseMapping(line.indent);
      }
      pos++;
      return parseScalar(line.text);
    }

    function parseSequence(seqIndent) {
      const arr = [];
      while (pos < lines.length) {
        const line = lines[pos];
        if (line.indent < seqIndent) break;
        if (line.indent > seqIndent) break;
        if (!(line.text.startsWith('- ') || line.text === '-')) break;
        const rest = line.text === '-' ? '' : line.text.slice(2).trim();
        pos++;
        if (!rest) {
          if (pos < lines.length && lines[pos].indent > seqIndent) {
            arr.push(parseNode(lines[pos].indent));
          } else {
            arr.push(null);
          }
          continue;
        }
        if (rest === '|' || rest === '>' || rest === '|-' || rest === '>-' || rest === '|+' || rest === '>+') {
          arr.push(readBlockScalar(seqIndent, rest));
          continue;
        }
        const colonIdx = findUnquotedColon(rest);
        if (colonIdx !== -1 && !rest.startsWith('{') && !rest.startsWith('[')) {
          // Inline mapping inside sequence item
          const itemIndent = seqIndent + 2;
          const obj = {};
          const k = stripQuotes(rest.slice(0, colonIdx).trim());
          const vPart = rest.slice(colonIdx + 1).trim();
          if (vPart === '' || vPart === '|' || vPart === '>' || vPart === '|-' || vPart === '>-') {
            if (vPart === '|' || vPart === '>' || vPart === '|-' || vPart === '>-') {
              obj[k] = readBlockScalar(itemIndent, vPart);
            } else if (pos < lines.length && lines[pos].indent > itemIndent) {
              obj[k] = parseNode(lines[pos].indent);
            } else {
              obj[k] = null;
            }
          } else {
            obj[k] = resolveValue(vPart);
          }
          if (pos < lines.length && lines[pos].indent >= itemIndent) {
            const extra = parseMapping(lines[pos].indent);
            if (extra && typeof extra === 'object' && !Array.isArray(extra)) {
              Object.assign(obj, extra);
            }
          }
          arr.push(obj);
        } else {
          arr.push(resolveValue(rest));
        }
      }
      return arr;
    }

    function resolveValue(valText) {
      if (valText.startsWith('*')) {
        const name = valText.slice(1).trim();
        return Object.prototype.hasOwnProperty.call(anchors, name) ? anchors[name] : valText;
      }
      if (valText.startsWith('&')) {
        const sp = valText.indexOf(' ');
        if (sp !== -1) {
          const anchorName = valText.slice(1, sp);
          const val = parseScalar(valText.slice(sp + 1));
          anchors[anchorName] = val;
          return val;
        }
      }
      return parseScalar(valText);
    }

    function parseMapping(mapIndent) {
      const obj = {};
      while (pos < lines.length) {
        const line = lines[pos];
        if (line.indent < mapIndent) break;
        if (line.indent > mapIndent) break;
        if (line.text.startsWith('- ') || line.text === '-') break;
        const colonIdx = findUnquotedColon(line.text);
        if (colonIdx === -1) { pos++; continue; }
        const key = stripQuotes(line.text.slice(0, colonIdx).trim());
        const rest = line.text.slice(colonIdx + 1).trim();
        pos++;
        let anchorName = null;
        let effectiveRest = rest;
        if (effectiveRest.startsWith('&') && !effectiveRest.includes(' ')) {
          anchorName = effectiveRest.slice(1);
          effectiveRest = '';
        }
        let value;
        if (effectiveRest === '|' || effectiveRest === '>' || effectiveRest === '|-' || effectiveRest === '>-' || effectiveRest === '|+' || effectiveRest === '>+') {
          value = readBlockScalar(mapIndent, effectiveRest);
        } else if (effectiveRest === '') {
          if (pos < lines.length && lines[pos].indent > mapIndent) {
            value = parseNode(lines[pos].indent);
          } else if (pos < lines.length && lines[pos].indent === mapIndent && (lines[pos].text.startsWith('- ') || lines[pos].text === '-')) {
            value = parseSequence(mapIndent);
          } else {
            value = null;
          }
        } else {
          value = resolveValue(effectiveRest);
        }
        if (anchorName) anchors[anchorName] = value;
        if (key === '<<' && value && typeof value === 'object' && !Array.isArray(value)) {
          Object.assign(obj, value);
        } else {
          obj[key] = value;
        }
      }
      return obj;
    }

    return parseNode(lines[0].indent);
  }

  function parseTOML(input) {
    const root = {};
    let current = root;
    const rawLines = input.replace(/\r\n/g, '\n').split('\n');
    for (const raw of rawLines) {
      const line = stripComment(raw).trim();
      if (!line) continue;
      if (line.startsWith('[[') && line.endsWith(']]')) {
        const path = line.slice(2, -2).trim().split('.').map(stripQuotes);
        let target = root;
        for (let i = 0; i < path.length - 1; i++) {
          if (!target[path[i]] || typeof target[path[i]] !== 'object') target[path[i]] = {};
          target = target[path[i]];
        }
        const last = path[path.length - 1];
        if (!Array.isArray(target[last])) target[last] = [];
        const entry = {};
        target[last].push(entry);
        current = entry;
        continue;
      }
      if (line.startsWith('[') && line.endsWith(']')) {
        const path = line.slice(1, -1).trim().split('.').map(stripQuotes);
        let target = root;
        for (const seg of path) {
          if (!target[seg] || typeof target[seg] !== 'object') target[seg] = {};
          target = target[seg];
        }
        current = target;
        continue;
      }
      const eq = line.indexOf('=');
      if (eq !== -1) {
        const key = stripQuotes(line.slice(0, eq).trim());
        const val = parseScalar(line.slice(eq + 1));
        current[key] = val;
      }
    }
    return root;
  }

  function parseCSV(input, delimiter) {
    const rows = [];
    let row = [];
    let cell = '';
    let inQuotes = false;
    const text = input.replace(/\r\n/g, '\n').replace(/\r/g, '\n');
    for (let i = 0; i < text.length; i++) {
      const ch = text[i];
      if (inQuotes) {
        if (ch === '"' && text[i + 1] === '"') { cell += '"'; i++; }
        else if (ch === '"') { inQuotes = false; }
        else { cell += ch; }
      } else {
        if (ch === '"') { inQuotes = true; }
        else if (ch === delimiter) { row.push(cell); cell = ''; }
        else if (ch === '\n') { row.push(cell); rows.push(row); row = []; cell = ''; }
        else { cell += ch; }
      }
    }
    if (cell !== '' || row.length > 0) { row.push(cell); rows.push(row); }
    const nonEmpty = rows.filter(r => r.some(c => c.trim() !== ''));
    if (nonEmpty.length === 0) return { headers: [], rows: [] };
    const headers = nonEmpty[0];
    return { headers, rows: nonEmpty.slice(1) };
  }

  function parseXML(input) {
    const doc = new DOMParser().parseFromString(input, 'application/xml');
    const err = doc.querySelector('parsererror');
    if (err) throw new Error(err.textContent || 'Invalid XML');

    function nodeToObj(node) {
      if (node.nodeType === Node.TEXT_NODE || node.nodeType === Node.CDATA_SECTION_NODE) {
        const t = node.nodeValue.trim();
        return t || null;
      }
      if (node.nodeType !== Node.ELEMENT_NODE) return null;
      const obj = {};
      if (node.attributes && node.attributes.length > 0) {
        const attrs = {};
        for (const a of node.attributes) attrs['@' + a.name] = a.value;
        Object.assign(obj, attrs);
      }
      const childEls = Array.from(node.childNodes).filter(
        n => n.nodeType === Node.ELEMENT_NODE || (n.nodeType === Node.TEXT_NODE && n.nodeValue.trim() !== '')
      );
      if (childEls.length === 1 && childEls[0].nodeType === Node.TEXT_NODE && Object.keys(obj).length === 0) {
        return childEls[0].nodeValue.trim();
      }
      for (const child of childEls) {
        if (child.nodeType === Node.TEXT_NODE) {
          obj['#text'] = child.nodeValue.trim();
        } else {
          const val = nodeToObj(child);
          if (Object.prototype.hasOwnProperty.call(obj, child.nodeName)) {
            if (!Array.isArray(obj[child.nodeName])) obj[child.nodeName] = [obj[child.nodeName]];
            obj[child.nodeName].push(val);
          } else {
            obj[child.nodeName] = val;
          }
        }
      }
      return obj;
    }

    const root = doc.documentElement;
    return { [root.nodeName]: nodeToObj(root) };
  }

  global.NoolParsers = { parseYAML, parseTOML, parseCSV, parseXML };
})(window);
