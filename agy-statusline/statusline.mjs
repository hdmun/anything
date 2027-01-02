import fs from 'node:fs';
import os from 'node:os';
import path from 'node:path';
import { execFileSync } from 'node:child_process';

// ---------- stdin ----------
function readStdin() {
  try {
    return fs.readFileSync(0, 'utf8');
  } catch {
    return '';
  }
}

let raw = readStdin();
if (raw) raw = raw.replace(/^\uFEFF+/, '');

let parsed = null;
try {
  if (raw.trim()) parsed = JSON.parse(raw);
} catch {
  parsed = null;
}

const isTruthy =
  parsed !== null &&
  parsed !== false &&
  parsed !== 0 &&
  parsed !== '' &&
  !(Array.isArray(parsed) && parsed.length === 0);

if (!isTruthy) {
  process.stdout.write('statusline: no input\n');
  process.exit(0);
}

const j = typeof parsed === 'object' && !Array.isArray(parsed) ? parsed : {};

// ---------- helpers ----------
const ESC = '\x1b';
const C = (code, text) => `${ESC}[${code}m${text}${ESC}[0m`;
const Dim = '2';
const Cyan = '36';
const Blue = '34';
const Magenta = '35';
const Green = '32';
const Yellow = '33';
const Red = '31';
const Gray = '90';
const Sep = ` ${C(Gray, '|')} `;

const EMOJI_ROBOT = String.fromCodePoint(0x1f916);
const EMOJI_FOLDER = String.fromCodePoint(0x1f4c1);
const EMOJI_HERB = String.fromCodePoint(0x1f33f);
const EMOJI_BRAIN = String.fromCodePoint(0x1f9e0);
const EMOJI_HOURGLASS = String.fromCodePoint(0x23f3);
const EMOJI_ARROWS = String.fromCodePoint(0x1f504);
const EMOJI_MONEY = String.fromCodePoint(0x1f4b0);
const EMOJI_MEMO = String.fromCodePoint(0x1f4dd);

// Banker's rounding (MidpointRounding.ToEven) to match .NET [math]::Round
function bankersRound(x) {
  const f = Math.floor(x);
  const r = x - f;
  if (r > 0.5) return f + 1;
  if (r < 0.5) return f;
  return f % 2 === 0 ? f : f + 1;
}

function fmtTokens(n) {
  if (n == null) return '?';
  const v = Number(n);
  if (v >= 1000000) return `${Math.round(v / 1e5 + 1e-12) / 10}M`;
  if (v >= 1000) return `${Math.round(v / 1000 + 1e-12)}k`;
  return String(n);
}

function fmtSpan(sec) {
  const s = sec < 0 || !Number.isFinite(sec) ? 0 : sec;
  const d = Math.floor(s / 86400);
  const h = Math.floor((s % 86400) / 3600);
  const m = Math.floor((s % 3600) / 60);
  if (d > 0) return `${d}d${h}h`;
  if (h > 0) return `${h}h${m}m`;
  return `${m}m`;
}

function fmtMoney(n) {
  const neg = n < 0;
  const cents = Math.round(Math.abs(n) * 100 + 1e-12);
  const dollars = Math.floor(cents / 100);
  const rem = cents % 100;
  return `${neg ? '-' : ''}${dollars}.${rem < 10 ? '0' : ''}${rem}`;
}

// used% -> color (green < 50 <= yellow < 80 <= red)
function levelColor(used) {
  if (used >= 80) return Red;
  if (used >= 50) return Yellow;
  return Green;
}

function parseIntStrict(val) {
  if (val == null) return 0;
  const s = String(val).trim();
  if (!/^[+-]?\d+$/.test(s)) return 0;
  const n = Number(s);
  return Number.isSafeInteger(n) && n >= -2147483648 && n <= 2147483647 ? n : 0;
}

function parseUnixSeconds(str) {
  const ms = Date.parse(String(str));
  return Number.isNaN(ms) ? null : Math.floor(ms / 1000);
}

function getGitInfo(dir) {
  let out;
  try {
    out = execFileSync(
      'git',
      ['--no-optional-locks', '-C', dir, 'status', '--porcelain=v2', '--branch'],
      { encoding: 'utf8', stdio: ['ignore', 'pipe', 'ignore'], windowsHide: true }
    );
  } catch {
    return null;
  }
  let head = null;
  let dirty = false;
  for (const line of out.split(/\r?\n/)) {
    if (!line) continue;
    if (line.startsWith('# ')) {
      if (line.startsWith('# branch.head ')) {
        head = line.slice(14);
      }
    } else {
      dirty = true;
    }
  }
  if (!head) return null;
  let branch = head;
  if (head === '(detached)') {
    try {
      branch = execFileSync(
        'git',
        ['--no-optional-locks', '-C', dir, 'rev-parse', '--short', 'HEAD'],
        { encoding: 'utf8', stdio: ['ignore', 'pipe', 'ignore'], windowsHide: true }
      ).trim();
    } catch {
      return null;
    }
    if (!branch) return null;
  }
  return { branch, dirty };
}

function isWideCodePoint(cp) {
  return (
    (cp >= 0x1100 && cp <= 0x115f) ||
    (cp >= 0x2e80 && cp <= 0xa4cf) ||
    (cp >= 0xac00 && cp <= 0xd7a3) ||
    (cp >= 0xf900 && cp <= 0xfaff) ||
    (cp >= 0xff00 && cp <= 0xff60) ||
    cp >= 0x1f300
  );
}

function truncateRecap(recap, max) {
  const segmenter = new Intl.Segmenter(undefined, { granularity: 'grapheme' });
  let out = '';
  let w = 0;
  for (const { segment: g } of segmenter.segment(recap)) {
    const cp = g.codePointAt(0);
    const cw2 = isWideCodePoint(cp) ? 2 : 1;
    if (w + cw2 > max - 1) {
      out += '\u2026';
      break;
    }
    out += g;
    w += cw2;
  }
  return out;
}

// ---------- line 1: model / directory / git ----------
const line1 = [];

let effort = null;
if (j.model && typeof j.model.effort === 'string' && j.model.effort) {
  effort = j.model.effort;
}
if (j.model && j.model.display_name) {
  let modelName = String(j.model.display_name);
  if (effort) {
    const escaped = effort.replace(/[.*+?^${}()|[\]\\]/g, '\\$&');
    modelName = modelName.replace(new RegExp(`\\s*\\(${escaped}\\)\\s*$`, 'i'), '').trim();
  }
  let m = `${EMOJI_ROBOT} ${C(`1;${Cyan}`, modelName)}`;
  if (effort) m += ` ${C(Dim, `(${effort})`)}`;
  line1.push(m);
}

let dir = null;
if (j.workspace && j.workspace.current_dir) dir = j.workspace.current_dir;
if (!dir) dir = j.cwd;
if (dir) {
  const leaf = path.basename(dir) || dir;
  line1.push(`${EMOJI_FOLDER} ${C(Blue, leaf)}`);
}

const isGit = !j.vcs || j.vcs.type === 'git';
if (isGit && dir && fs.existsSync(dir)) {
  const git = getGitInfo(dir);
  if (git) {
    let b = `${EMOJI_HERB} ${C(Magenta, git.branch)}`;
    if (git.dirty) b += C(Yellow, '*');
    line1.push(b);
  }
}

// ---------- line 2: context / quota / cost ----------
const line2 = [];

const cw = j.context_window;
if (
  cw &&
  cw.used_percentage != null &&
  (Number(cw.context_window_size) > 0 || Number(cw.used_percentage) > 0 || cw.current_usage != null)
) {
  const pct = Math.min(100, Math.max(0, Number(cw.used_percentage)));
  const width = 10;
  const filled = bankersRound((pct / 100) * width);
  const col = levelColor(pct);
  const bar = C(col, '\u2588'.repeat(filled)) + C(Gray, '\u2591'.repeat(width - filled));
  line2.push(`${EMOJI_BRAIN} ${bar} ${C(col, `${Math.round(pct)}%`)}`);
  if (cw.total_input_tokens != null && Number(cw.context_window_size) > 0) {
    line2.push(C(Dim, `${fmtTokens(cw.total_input_tokens)}/${fmtTokens(cw.context_window_size)}`));
  }
}

let qt = j.quota;
const now = Math.floor(Date.now() / 1000);
// quota is absent before the first response -> keep the last value in the agy config dir.
// reset_in_seconds is relative, so the cache stores an absolute reset_at (unix seconds) instead.
const qtCache = path.join(os.homedir(), '.gemini', 'antigravity-cli', 'statusline-quota.json');
if (qt && typeof qt === 'object' && !Array.isArray(qt)) {
  try {
    const saved = {};
    for (const [k, o] of Object.entries(qt)) {
      if (o && typeof o === 'object' && !Array.isArray(o)) {
        const c = {};
        for (const [qk, qv] of Object.entries(o)) {
          if (qk !== 'reset_in_seconds') c[qk] = qv;
        }
        if (o.reset_in_seconds != null && Number(o.reset_in_seconds) > 0) {
          c.reset_at = now + bankersRound(Number(o.reset_in_seconds));
        }
        saved[k] = c;
      } else {
        saved[k] = o;
      }
    }
    let old = null;
    try {
      old = fs.readFileSync(qtCache, 'utf8');
    } catch {}
    // reset_at jitters by a second or two between calls: keep the cached one when close
    if (old != null) {
      try {
        const prev = JSON.parse(old);
        if (prev && typeof prev === 'object' && !Array.isArray(prev)) {
          for (const [k, c] of Object.entries(saved)) {
            const pv = prev[k];
            if (
              c &&
              typeof c === 'object' &&
              !Array.isArray(c) &&
              Object.hasOwn(c, 'reset_at') &&
              pv &&
              typeof pv === 'object' &&
              pv.reset_at != null &&
              Math.abs(Number(pv.reset_at) - c.reset_at) <= 5
            ) {
              c.reset_at = Math.trunc(Number(pv.reset_at));
            }
          }
        }
      } catch {}
    }
    const txt = JSON.stringify(saved);
    // agy calls this every ~300ms: skip the write when nothing changed
    if (old !== txt) {
      fs.writeFileSync(qtCache, txt, 'utf8');
    }
  } catch {}
} else {
  try {
    qt = JSON.parse(fs.readFileSync(qtCache, 'utf8'));
  } catch {
    qt = null;
  }
  if (qt && typeof qt === 'object' && !Array.isArray(qt)) {
    for (const o of Object.values(qt)) {
      if (!o || typeof o !== 'object' || Array.isArray(o)) continue;
      let resetAt = null;
      if (o.reset_at != null) {
        resetAt = Number(o.reset_at);
      } else if (o.reset_time) {
        resetAt = parseUnixSeconds(o.reset_time);
      }
      if (resetAt != null && !Number.isNaN(resetAt) && resetAt <= now) {
        // cached window already reset -> 0% used, no reset time
        o.remaining_fraction = 1;
        delete o.reset_time;
      } else if (resetAt != null && !Number.isNaN(resetAt)) {
        o.reset_in_seconds = resetAt - now;
      }
    }
  }
}

if (qt && typeof qt === 'object' && !Array.isArray(qt)) {
  const modelKey = j.model ? `${j.model.id ?? ''} ${j.model.display_name ?? ''}` : '';
  const buckets = /gemini/i.test(modelKey)
    ? [
        ['gemini-5h', '5h'],
        ['gemini-weekly', '7d'],
      ]
    : [
        ['3p-5h', '5h'],
        ['3p-weekly', '7d'],
      ];
  const lims = [];
  for (const [key, label] of buckets) {
    if (!Object.hasOwn(qt, key)) continue;
    const o = qt[key];
    if (!o || typeof o !== 'object' || o.disabled === true || o.remaining_fraction == null) continue;
    const used = 100 - Math.min(100, Math.max(0, Number(o.remaining_fraction) * 100));
    let s = `${label} ${C(levelColor(used), `${Math.round(used)}%`)}`;
    let resetSec = 0;
    if (o.reset_in_seconds != null && Number(o.reset_in_seconds) > 0) {
      resetSec = Number(o.reset_in_seconds);
    } else if (o.reset_time) {
      const ts = parseUnixSeconds(o.reset_time);
      if (ts != null && ts > now) resetSec = ts - now;
    }
    if (resetSec > 0) {
      s += ` ${C(Dim, `(${EMOJI_ARROWS} ${fmtSpan(resetSec)})`)}`;
    }
    lims.push(s);
  }
  if (lims.length === 0) {
    for (const [name, o] of Object.entries(qt)) {
      if (!o || typeof o !== 'object' || o.disabled === true || o.remaining_fraction == null) continue;
      const used = 100 - Math.min(100, Math.max(0, Number(o.remaining_fraction) * 100));
      let s = `${name} ${C(levelColor(used), `${Math.round(used)}%`)}`;
      if (o.reset_in_seconds != null && Number(o.reset_in_seconds) > 0) {
        s += ` ${C(Dim, `(${EMOJI_ARROWS} ${fmtSpan(Number(o.reset_in_seconds))})`)}`;
      }
      lims.push(s);
    }
  }
  if (lims.length > 0) line2.push(`${EMOJI_HOURGLASS} ${lims.join('  ')}`);
}

if (j.cost && j.cost.total_usd != null) {
  line2.push(`${EMOJI_MONEY} ${C(Green, `$${fmtMoney(Number(j.cost.total_usd))}`)}`);
}

// ---------- line 3: conversation title as summary ----------
let line3 = null;
let recap = null;
if (typeof j.conversation_title === 'string' && j.conversation_title) {
  recap = j.conversation_title.replace(/\s+/g, ' ').trim();
}
if (recap) {
  let cols = parseIntStrict(process.env.COLUMNS);
  if (cols <= 0 && j.terminal_width) {
    cols = parseIntStrict(j.terminal_width);
  }
  if (cols <= 0) cols = 120;
  const max = Math.max(10, cols - 14); // emoji + 'recap: ' + margin
  line3 = `${EMOJI_MEMO} ${C(Gray, 'recap:')} ${truncateRecap(recap, max)}`;
}

// ---------- output ----------
const out = [];
if (line1.length > 0) out.push(line1.join(Sep));
if (line2.length > 0) out.push(line2.join(Sep));
if (line3) out.push(line3);
if (out.length > 0) process.stdout.write(`${out.join('\n')}\n`);
