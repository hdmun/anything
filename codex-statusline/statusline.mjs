// A Codex statusline provider using newline-delimited MCP over stdio.
// statusline.py 와 같은 출력·캐시·오류 코드를 낸다. 한쪽을 고치면 다른 쪽도 맞춘다.

import fs from 'node:fs';
import os from 'node:os';
import path from 'node:path';
import { fileURLToPath } from 'node:url';

const URI = 'ui://codex-statusline/footer';
const TOOL = {
  name: 'statusline',
  title: 'Codex 사용량 statusline',
  description: 'Show the model, workspace, context, limits and cost.',
  inputSchema: { type: 'object', properties: {} },
  _meta: {
    'openai/ui': { entrypoints: [{ type: 'statusline', resourceUri: URI }] },
  },
};

// ---------- Python semantics ----------
// Python 의 KeyError 자리. -32601 로 답한다. 그 밖의 예외는 -32602 다.
class MissingKey extends Error {}

const isObject = (value) => value !== null && typeof value === 'object' && !Array.isArray(value);

function truthy(value) {
  if (Array.isArray(value)) return value.length > 0;
  if (isObject(value)) return Object.keys(value).length > 0;
  return Boolean(value);
}

// dict.get: 객체가 아니면 던진다. 키가 있고 값이 null 이면 null 을 돌려준다.
function get(object, key, fallback = null) {
  if (!isObject(object)) throw new TypeError('not an object');
  return Object.hasOwn(object, key) ? object[key] : fallback;
}

function num(value) {
  if (typeof value === 'boolean') return Number(value);
  if (typeof value !== 'number') throw new TypeError('not a number');
  return value;
}

function str(value) {
  if (typeof value !== 'string') throw new TypeError('not a string');
  return value;
}

// Python 의 f"{value:.<digits>f}". toFixed 와 달리 정확히 절반인 값은 짝수 쪽으로 반올림한다.
function fixed(value, digits) {
  const rounded = value.toFixed(digits);
  // 정확히 절반인 값은 2^-(digits+1) 의 배수뿐이고, 그때 longer 는 오차 없는 값이다.
  const longer = value.toFixed(digits + 1);
  if (!Number.isInteger(value * 2 ** (digits + 1)) || !longer.endsWith('5')) return rounded;
  const truncated = longer.slice(0, -1).replace(/\.$/, '');
  return Number(truncated.at(-1)) % 2 === 0 ? truncated : rounded;
}

// Python json.dumps 와 같은 구분자(", " / ": ")로 쓴다.
function dumps(value, { ascii = false, sortKeys = false } = {}) {
  const write = (v) => {
    if (Array.isArray(v)) return `[${v.map(write).join(', ')}]`;
    if (isObject(v)) {
      const keys = Object.keys(v);
      if (sortKeys) keys.sort();
      return `{${keys.map((k) => `${write(k)}: ${write(v[k])}`).join(', ')}}`;
    }
    return JSON.stringify(v);
  };
  const text = write(value);
  if (!ascii) return text;
  return text.replace(/[\u007f-\uffff]/g, (c) => `\\u${c.charCodeAt(0).toString(16).padStart(4, '0')}`);
}

// ntpath.basename: 드라이브(C:)와 UNC 공유(\\server\share)는 이름으로 보지 않는다.
function ntBasename(value) {
  const p = value.replaceAll('/', '\\');
  let rest = p;
  if (p.startsWith('\\\\')) {
    const share = p.indexOf('\\', p.slice(0, 8).toUpperCase() === '\\\\?\\UNC\\' ? 8 : 2);
    const end = share < 0 ? -1 : p.indexOf('\\', share + 1);
    rest = end < 0 ? '' : p.slice(end);
  } else if (p[1] === ':') {
    rest = p.slice(2);
  }
  return rest.slice(rest.lastIndexOf('\\') + 1);
}

// 잘못된 UTF-8 은 던진다.
const decode = (bytes, ignoreBOM) => new TextDecoder('utf-8', { fatal: true, ignoreBOM }).decode(bytes);

// ---------- rate limit cache ----------
// Per-account file: CODEX_HOME, else the install dir <CODEX_HOME>/statusline/, else ~/.codex.
function cachePath() {
  let base = process.env.CODEX_HOME;
  if (!base) {
    const here = path.dirname(fs.realpathSync(fileURLToPath(import.meta.url)));
    base = path.basename(here) === 'statusline' ? path.dirname(here) : path.join(os.homedir(), '.codex');
  }
  return path.join(base, 'statusline-rate-limits.json');
}

let written = null;

// Return [limits, fromCache]. Save fresh limits only when they change; ignore I/O errors.
function rateLimits(state) {
  const limits = get(get(state, 'account', {}), 'rate_limits');
  if (truthy(limits)) {
    const text = dumps(limits, { sortKeys: true });
    if (text !== written) {
      try {
        fs.writeFileSync(cachePath(), text, 'utf8');
        written = text;
      } catch {}
    }
    return [limits, false];
  }
  try {
    const cached = JSON.parse(decode(fs.readFileSync(cachePath()), true));
    if (Array.isArray(cached)) return [cached.filter(isObject), true];
  } catch {}
  return [[], false];
}

// ---------- render ----------
const level = (used) => (used >= 80 ? 'red' : used >= 50 ? 'yellow' : 'green');
const clamp = (value) => Math.max(0, Math.min(100, value));

function tokens(value) {
  if (value >= 1_000_000) return `${fixed(value / 1_000_000, 1).replace(/\.?0+$/, '')}M`;
  return value >= 1000 ? `${fixed(value / 1000, 0)}k` : String(value);
}

function span(seconds) {
  const minutes = Math.floor(Math.max(0, Math.trunc(seconds)) / 60);
  const hours = Math.floor(minutes / 60);
  const days = Math.floor(hours / 24);
  if (days) return `${days}d${hours % 24}h`;
  return hours ? `${hours}h${minutes % 60}m` : `${minutes}m`;
}

const text = (label, color = 'status-metadata', props = {}) => ({
  type: 'text',
  props: { color, ...props },
  children: [label],
});

function add(items, ...parts) {
  if (items.length) items.push(text('|'));
  items.push({ type: 'text', children: parts });
}

function windowName(key, duration) {
  if (duration === null) return key === 'primary_limit' ? 'primary' : 'secondary';
  const minutes = num(duration);
  if (minutes && minutes % 1440 === 0) return `${minutes / 1440}d`;
  if (minutes && minutes % 60 === 0) return `${minutes / 60}h`;
  return span(minutes * 60);
}

// Use the displayed thread's snapshot; limits fall back to the cache; default context usage to zero.
function render(state) {
  const thread = get(state, 'thread', {});
  const identity = [];
  const metrics = [];

  const model = get(thread, 'model', {});
  const displayName = get(model, 'display_name');
  if (truthy(displayName)) {
    const parts = ['🤖 ', text(displayName, 'status-model', { weight: 'bold' })];
    const reasoning = get(model, 'reasoning_level');
    if (truthy(reasoning)) parts.push(text(` (${reasoning})`));
    add(identity, ...parts);
  }
  const cwd = get(get(thread, 'workspace', {}), 'cwd');
  if (truthy(cwd)) {
    add(identity, '📁 ', text(ntBasename(str(cwd).replace(/[/\\]+$/, '')) || cwd, 'status-path'));
  }

  const usage = get(thread, 'usage', {});
  const context = get(usage, 'context', {});
  const rawPercentage = get(context, 'used_percentage');
  const percentage = truthy(rawPercentage) ? num(rawPercentage) : 0;
  const filled = Math.floor(clamp(percentage) / 10 + 0.5);
  add(
    metrics,
    '🧠 ',
    text('█'.repeat(filled), level(percentage)),
    text('░'.repeat(10 - filled)),
    text(` ${fixed(percentage, 0)}%`, level(percentage)),
  );
  const usedTokens = get(context, 'used_tokens');
  const size = get(context, 'context_window_size');
  if (usedTokens !== null && size !== null) {
    add(metrics, text(`${tokens(num(usedTokens))}/${tokens(num(size))}`));
  }

  const [limits, fromCache] = rateLimits(state);
  const now = Date.now() / 1000;
  for (const limit of limits) {
    const windows = [];
    for (const key of ['primary_limit', 'secondary_limit']) {
      const window = get(limit, key);
      if (!truthy(window)) continue;
      const name = windowName(key, get(window, 'window_minutes'));
      if (!Object.hasOwn(window, 'used_percent')) throw new MissingKey('used_percent');
      let used = clamp(num(window.used_percent));
      let resetsAt = get(window, 'resets_at');
      if (resetsAt !== null) resetsAt = num(resetsAt);
      if (fromCache && resetsAt !== null && resetsAt <= now) {
        used = 0; // cached window already reset
        resetsAt = null;
      }
      if (windows.length) windows.push('  ');
      windows.push(`${name} `, text(`${fixed(used, 0)}%`, level(used)));
      if (resetsAt !== null) windows.push(text(` (🔄 ${span(resetsAt - now)})`));
    }
    if (windows.length) {
      const name = [get(limit, 'limit_name'), get(limit, 'limit_id')].find(truthy) ?? '한도';
      add(metrics, '⏳ ', text(`${str(name)} `), ...windows);
    }
  }

  const cost = get(get(usage, 'cost', {}), 'total_cost_usd');
  if (cost !== null) add(metrics, '💰 ', text(`$${fixed(num(cost), 2)}`, 'green'));

  const row = (wrap, children) => ({ type: 'row', props: { gap: 1, wrap }, children });
  // metrics 에는 컨텍스트 게이지가 늘 있다.
  const groups = identity.length ? [row('nowrap', identity), text('|')] : [];
  groups.push(row('wrap', metrics));
  return row('wrap', groups);
}

// ---------- MCP ----------
function respond(method, params) {
  switch (method) {
    case 'initialize':
      return {
        protocolVersion: '2025-06-18',
        capabilities: { tools: {}, resources: {} },
        serverInfo: { name: 'codex-statusline', version: '1.0' },
      };
    case 'ping':
      return {};
    case 'tools/list':
      return { tools: [TOOL] };
    case 'tools/call':
      if (get(params, 'name') !== TOOL.name) throw new Error('Unknown tool name');
      return { content: [{ type: 'text', text: `The statusline resource is ${URI}.` }] };
    case 'resources/list':
      return { resources: [{ name: 'footer', uri: URI, mimeType: 'application/json' }] };
    case 'resources/templates/list':
      return { resourceTemplates: [] };
    case 'resources/read': {
      if (get(params, 'uri') !== URI) throw new Error('Unknown resource URI');
      const state = get(get(params, '_meta', {}), 'com.openai/codex-statusline-state', {});
      return { contents: [{ uri: URI, mimeType: 'application/json', text: dumps(render(state)) }] };
    }
    default:
      throw new MissingKey(method);
  }
}

// 요청 한 줄(바이트)의 답을 돌려준다. 알림이면 null.
function handle(line) {
  const reply = { jsonrpc: '2.0', id: null };
  const fail = (code, message) => ({ ...reply, error: { code, message } });
  try {
    const source = decode(line, false);
    let request;
    try {
      request = JSON.parse(source);
    } catch {
      return fail(-32700, 'Parse error');
    }
    if (!isObject(request) || typeof get(request, 'method') !== 'string') {
      return fail(-32600, 'Invalid request');
    }
    if (!Object.hasOwn(request, 'id')) return null;
    reply.id = request.id;
    return { ...reply, result: respond(request.method, get(request, 'params', {})) };
  } catch (error) {
    if (error instanceof MissingKey) return fail(-32601, 'Method not found');
    return fail(-32602, 'Invalid parameters');
  }
}

function answer(line) {
  const reply = handle(line);
  if (reply) process.stdout.write(`${dumps(reply, { ascii: true })}\n`);
}

// 여러 바이트 글자가 조각 경계에 걸려도 깨지지 않게 바이트로 줄을 나눈다.
let pending = [];
for await (const chunk of process.stdin) {
  let start = 0;
  for (let end; (end = chunk.indexOf(0x0a, start)) >= 0; start = end + 1) {
    answer(Buffer.concat([...pending, chunk.subarray(start, end)]));
    pending = [];
  }
  if (start < chunk.length) pending.push(chunk.subarray(start));
}
if (pending.length) answer(Buffer.concat(pending));
