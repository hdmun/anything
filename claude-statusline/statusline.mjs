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
const EMOJI_STOPWATCH = String.fromCodePoint(0x23f1);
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
for (const c of [j.effort, j.model?.effort, j.effort_level]) {
  if (typeof c === 'string' && c) {
    effort = c;
    break;
  }
  if (c && typeof c === 'object' && c.level) {
    effort = c.level;
    break;
  }
}
if (!effort && process.env.CLAUDE_CODE_EFFORT_LEVEL) {
  effort = process.env.CLAUDE_CODE_EFFORT_LEVEL;
}
if (j.model && j.model.display_name) {
  let m = `${EMOJI_ROBOT} ${C(`1;${Cyan}`, j.model.display_name)}`;
  if (effort) m += ` ${C(Dim, `(${effort})`)}`;
  line1.push(m);
}

let dir = j.workspace?.current_dir || null;
if (!dir) dir = j.cwd;
if (dir) {
  const leaf = path.basename(dir) || dir;
  line1.push(`${EMOJI_FOLDER} ${C(Blue, leaf)}`);
}

if (dir && fs.existsSync(dir)) {
  const git = getGitInfo(dir);
  if (git) {
    let b = `${EMOJI_HERB} ${C(Magenta, git.branch)}`;
    if (git.dirty) b += C(Yellow, '*');
    line1.push(b);
  }
}

// ---------- line 2: context / limits / cost / time ----------
const line2 = [];

const cw = j.context_window;
// always shown: no usage yet (new session / after /clear) -> empty gauge, 0%
const pct = cw && cw.used_percentage != null ? Math.min(100, Math.max(0, Number(cw.used_percentage))) : 0;
const width = 10;
const filled = bankersRound((pct / 100) * width);
const col = levelColor(pct);
const bar = C(col, '\u2588'.repeat(filled)) + C(Gray, '\u2591'.repeat(width - filled));
line2.push(`${EMOJI_BRAIN} ${bar} ${C(col, `${Math.round(pct)}%`)}`);
const usedTokens = cw && cw.total_input_tokens != null ? cw.total_input_tokens : 0;
const sizeTokens = cw && cw.context_window_size ? fmtTokens(cw.context_window_size) : '?';
line2.push(C(Dim, `${fmtTokens(usedTokens)}/${sizeTokens}`));

const now = Math.floor(Date.now() / 1000);
let rl = j.rate_limits;
// rate_limits is absent until the first API response -> keep the last value per account config dir
const rlDir = process.env.CLAUDE_CONFIG_DIR || path.join(os.homedir(), '.claude');
const rlCache = path.join(rlDir, 'statusline-rate-limits.json');
let rlStale = false;
if (rl) {
  try {
    const txt = JSON.stringify(rl);
    let old = null;
    try {
      old = fs.readFileSync(rlCache, 'utf8');
    } catch {}
    if (old !== txt) {
      fs.writeFileSync(rlCache, txt, 'utf8');
    }
  } catch {}
} else {
  try {
    rl = JSON.parse(fs.readFileSync(rlCache, 'utf8'));
  } catch {
    rl = null;
  }
  rlStale = true;
}

if (rl && typeof rl === 'object') {
  const lims = [];
  for (const [key, label] of [
    ['five_hour', '5h'],
    ['seven_day', '7d'],
    ['spend_limit', 'spend'],
  ]) {
    const o = rl[key];
    if (o && o.used_percentage != null) {
      let used = Math.min(100, Math.max(0, Number(o.used_percentage)));
      // cached window already reset -> 0%, no reset time
      const expired = rlStale && Boolean(o.resets_at) && Number(o.resets_at) <= now;
      if (expired) used = 0;
      let s = `${label} ${C(levelColor(used), `${Math.round(used)}%`)}`;
      if (o.resets_at && !expired) {
        s += ` ${C(Dim, `(${EMOJI_ARROWS} ${fmtSpan(Number(o.resets_at) - now)})`)}`;
      }
      lims.push(s);
    }
  }
  if (lims.length > 0) line2.push(`${EMOJI_HOURGLASS} ${lims.join('  ')}`);
}

if (j.cost && j.cost.total_cost_usd != null) {
  line2.push(`${EMOJI_MONEY} ${C(Green, `$${fmtMoney(Number(j.cost.total_cost_usd))}`)}`);
}
if (j.cost && j.cost.total_duration_ms != null) {
  line2.push(`${EMOJI_STOPWATCH} ${fmtSpan(Number(j.cost.total_duration_ms) / 1000)}`);
}

// ---------- line 3: latest recap (away_summary) from transcript ----------
const TAIL_BYTES = 2 * 1024 * 1024;
let recap = null;
const tp = j.transcript_path;
if (tp && typeof tp === 'string') {
  let fd;
  try {
    // read only the tail of the transcript to stay fast
    fd = fs.openSync(tp, 'r');
    const { size } = fs.fstatSync(fd);
    const take = Math.min(size, TAIL_BYTES);
    if (take > 0) {
      const buf = Buffer.allocUnsafe(take);
      let offset = 0;
      while (offset < take) {
        const n = fs.readSync(fd, buf, offset, take - offset, size - take + offset);
        if (n <= 0) break;
        offset += n;
      }
      const text = buf.toString('utf8', 0, offset);
      const lines = text.split('\n');
      for (let i = lines.length - 1; i >= 0; i--) {
        const line = lines[i];
        if (!line.includes('"away_summary"')) continue;
        try {
          const o = JSON.parse(line);
          if (o && o.subtype === 'away_summary' && o.content) {
            recap = String(o.content);
            break;
          }
        } catch {}
      }
    }
  } catch {} finally {
    if (fd !== undefined) {
      try {
        fs.closeSync(fd);
      } catch {}
    }
  }
}

let line3 = null;
if (recap) {
  recap = recap
    .replace(/\s*\(turn off recaps in \/config\)\s*$/i, '')
    .replace(/\s+/g, ' ')
    .trim();
  // fit to terminal width: wide chars (Hangul/CJK/emoji) take 2 columns
  let cols = parseIntStrict(process.env.COLUMNS);
  if (cols <= 0) cols = 120;
  const max = cols - 14; // emoji + 'recap: ' + margin for Claude Code's own spacing
  line3 = `${EMOJI_MEMO} ${C(Gray, 'recap:')} ${truncateRecap(recap, max)}`;
}

// ---------- output ----------
const out = [];
if (line1.length > 0) out.push(line1.join(Sep));
if (line2.length > 0) out.push(line2.join(Sep));
if (line3) out.push(line3);
if (out.length > 0) process.stdout.write(`${out.join('\n')}\n`);
