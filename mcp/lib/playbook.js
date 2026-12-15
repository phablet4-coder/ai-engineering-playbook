// Read-only access to the playbook's standard files. Nothing here writes a file or calls the network.
// The standard files (standards/*.md, standards/versions.json, templates/project-profile.md) are the source of
// truth; this module only reads and searches them.

import { execFile, execFileSync } from 'node:child_process';
import fs from 'node:fs';
import os from 'node:os';
import path from 'node:path';
import { fileURLToPath } from 'node:url';

/** An error whose message is safe and useful to show the person using the client. */
export class UserError extends Error {}

const HERE = path.dirname(fileURLToPath(import.meta.url));

export const ORGS = ['orga', 'orgb'];
/** Owners a project can have: an organization with a standard in standards/, or 'personal' (no organization standard). */
export const OWNERS = [...ORGS, 'personal'];
export const SHAPES = ['desktop', 'web', 'web-and-desktop'];
export const USERS = ['staff', 'students', 'families'];

const ORG_NAMES = { orga: 'Org A', orgb: 'Org B', personal: 'Personal' };
const ORG_FILES = { orga: 'org-a.md', orgb: 'org-b.md' };
const SHAPE_NAMES = { desktop: 'Desktop', web: 'Web', 'web-and-desktop': 'Web and desktop' };
const SHAPE_ROW_PATTERNS = { desktop: /^desktop only$/i, web: /^web only$/i, 'web-and-desktop': /^web and desktop$/i };
const SHAPE_FILES = {
  desktop: ['shape-desktop.md'],
  web: ['shape-web.md'],
  'web-and-desktop': ['shape-web-desktop.md', 'shape-desktop.md', 'shape-web.md'],
};

// ---------- an organization playbook (org/org.json) ----------

const ctxCache = new Map();

/**
 * Which organizations this playbook serves, and where its standards are. The base playbook serves the example
 * organizations (Org A, Org B) and Personal from standards/. An organization playbook has org/org.json and serves that
 * one organization from org/standards/ (org/README.md).
 */
export function orgContext(root) {
  if (ctxCache.has(root)) return ctxCache.get(root);
  const file = path.join(root, 'org', 'org.json');
  let ctx = {
    single: null,
    owners: OWNERS,
    names: ORG_NAMES,
    files: ORG_FILES,
    stdDir: path.join(root, 'standards'),
    templateFile: path.join(root, 'templates', 'project-profile.md'),
  };
  // PLAYBOOK_IGNORE_ORG=1 (the test suites) reads the playbook as the base, with the example organizations.
  if (process.env.PLAYBOOK_IGNORE_ORG !== '1' && fs.existsSync(file)) {
    let j;
    try {
      j = JSON.parse(readText(file));
    } catch {
      throw new UserError('org/org.json is not valid JSON. Fix the file in the playbook.');
    }
    if (!j.id || !j.name) throw new UserError('org/org.json needs an "id" and a "name".');
    const toMcp = (x) => (x === 'webdesktop' ? 'web-and-desktop' : x);
    const shapes = (j.shapes || []).map(toMcp);
    const tpl = path.join(root, 'org', 'templates', 'project-profile.md');
    ctx = {
      single: { ...j, shapes, defaultShape: toMcp(j.defaultShape) || shapes[0] || 'web' },
      owners: [j.id],
      names: { [j.id]: j.name },
      files: { [j.id]: j.standardFile || 'org.md' },
      stdDir: path.join(root, 'org', 'standards'),
      templateFile: fs.existsSync(tpl) ? tpl : ctx.templateFile,
    };
  }
  ctxCache.set(root, ctx);
  return ctx;
}

// ---------- locating the playbook ----------

/**
 * The playbook root: PLAYBOOK_ROOT when set, else the folder above mcp/ (works from any clone).
 * It must hold standards/README.md.
 */
export function findPlaybookRoot(env = process.env) {
  // MCP clients pass settings without a shell, so expand a leading ~ here.
  const root = path.resolve(env.PLAYBOOK_ROOT && env.PLAYBOOK_ROOT.trim() ? expandHome(env.PLAYBOOK_ROOT.trim()) : path.join(HERE, '..', '..'));
  if (!fs.existsSync(path.join(root, 'standards', 'README.md'))) {
    const how = env.PLAYBOOK_ROOT ? 'PLAYBOOK_ROOT points at' : 'The server expected the playbook at';
    throw new UserError(`${how} ${root}, but there is no standards/README.md there. Set PLAYBOOK_ROOT to the playbook folder.`);
  }
  return root;
}

/** Playbook version: PLAYBOOK_VERSION env, else `git describe`, else a PLAYBOOK_VERSION file, else "unknown". */
export function playbookVersion(root, env = process.env) {
  if (env.PLAYBOOK_VERSION && env.PLAYBOOK_VERSION.trim()) return env.PLAYBOOK_VERSION.trim();
  try {
    const out = execFileSync('git', ['-C', root, 'describe', '--tags', '--always', '--dirty'], {
      encoding: 'utf8',
      stdio: ['ignore', 'pipe', 'ignore'],
      timeout: 5000,
      windowsHide: true,
    }).trim();
    if (out) return out;
  } catch {
    // not a git clone, or git missing: fall through
  }
  try {
    const file = fs.readFileSync(path.join(root, 'PLAYBOOK_VERSION'), 'utf8').trim();
    if (file) return file;
  } catch {
    // no file
  }
  return 'unknown';
}

// ---------- reading files ----------

function readText(file) {
  return fs.readFileSync(file, 'utf8').replace(/^\uFEFF/, '').replace(/\r\n/g, '\n');
}

/** The standard files (standards/*.md), sorted, README first. */
export function listStandardFiles(root) {
  const names = fs
    .readdirSync(orgContext(root).stdDir, { withFileTypes: true })
    .filter((d) => d.isFile() && d.name.toLowerCase().endsWith('.md'))
    .map((d) => d.name);
  names.sort((a, b) => (a === 'README.md' ? -1 : b === 'README.md' ? 1 : a.localeCompare(b)));
  return names;
}

/**
 * Resolve a name the client gave ("org-b", "org-b.md", "standards/org-b.md") to a file in the listing.
 * Anything not in the listing is refused, so no path can leave the standards folder.
 */
export function resolveStandardName(root, name) {
  const files = listStandardFiles(root);
  const raw = String(name ?? '').trim();
  let candidate = raw.replace(/^standards[\\/]/i, '');
  if (!candidate || /[\\/]/.test(candidate) || candidate.includes('..') || candidate.includes('\0')) {
    throw new UserError(`"${raw}" is not a standard file name. Use one of: ${files.join(', ')}.`);
  }
  if (!candidate.toLowerCase().endsWith('.md')) candidate += '.md';
  const hit = files.find((f) => f.toLowerCase() === candidate.toLowerCase());
  if (!hit) throw new UserError(`There is no standard file called "${raw}". Use one of: ${files.join(', ')}.`);
  return hit;
}

export function readStandard(root, name) {
  const file = resolveStandardName(root, name);
  return { file, text: readText(path.join(orgContext(root).stdDir, file)) };
}

export function readVersions(root) {
  const file = path.join(orgContext(root).stdDir, 'versions.json');
  if (!fs.existsSync(file)) throw new UserError('standards/versions.json is missing from the playbook.');
  const text = readText(file);
  let json;
  try {
    json = JSON.parse(text);
  } catch {
    throw new UserError('standards/versions.json is not valid JSON. Fix the file in the playbook.');
  }
  return { text, json };
}

export function readProfileTemplate(root) {
  const file = orgContext(root).templateFile;
  if (!fs.existsSync(file)) throw new UserError('templates/project-profile.md is missing from the playbook.');
  return readText(file);
}

// ---------- markdown sections ----------

/** GitHub-style heading anchor. */
export function slugify(heading) {
  return heading
    .toLowerCase()
    .replace(/[`*_~]/g, '')
    .replace(/[^\p{L}\p{N}\s-]/gu, '')
    .trim()
    .replace(/\s/g, '-');
}

/**
 * Split markdown into sections, one per heading (#..######), ignoring headings inside code fences.
 * Each section: { heading, level, trail (parent headings), start, end (line indexes), body }.
 */
export function parseSections(text) {
  const lines = text.split('\n');
  const heads = [];
  let fence = null;
  lines.forEach((line, i) => {
    const f = line.match(/^\s*(```|~~~)/);
    if (f) {
      if (!fence) fence = f[1];
      else if (f[1] === fence) fence = null;
      return;
    }
    if (fence) return;
    const m = line.match(/^(#{1,6})\s+(.+?)\s*#*\s*$/);
    if (m) heads.push({ level: m[1].length, heading: m[2].trim(), line: i });
  });
  const sections = [];
  const stack = [];
  heads.forEach((h, idx) => {
    while (stack.length && stack[stack.length - 1].level >= h.level) stack.pop();
    const trail = stack.map((s) => s.heading);
    stack.push(h);
    // A section runs to the next heading of the same or higher level (so it includes its subsections) ...
    let end = lines.length;
    for (let j = idx + 1; j < heads.length; j++) {
      if (heads[j].level <= h.level) {
        end = heads[j].line;
        break;
      }
    }
    // ... while its own text (for search) stops at the next heading of any level.
    const ownEnd = idx + 1 < heads.length ? heads[idx + 1].line : lines.length;
    sections.push({
      heading: h.heading,
      level: h.level,
      trail,
      start: h.line,
      end,
      body: lines.slice(h.line, end).join('\n').trimEnd(),
      ownBody: lines.slice(h.line + 1, ownEnd).join('\n').trim(),
    });
  });
  return sections;
}

/** One section of a standard file, found by heading (exact match first, then "contains"). */
export function readSection(root, name, heading) {
  const { file, text } = readStandard(root, name);
  const sections = parseSections(text);
  const want = String(heading ?? '').trim().replace(/^#+\s*/, '').toLowerCase();
  const wantSlug = slugify(want);
  let hit =
    sections.find((s) => s.heading.toLowerCase() === want) ||
    sections.find((s) => slugify(s.heading) === wantSlug) ||
    sections.find((s) => s.heading.toLowerCase().includes(want));
  if (!want || !hit) {
    const list = sections.map((s) => `${'#'.repeat(s.level)} ${s.heading}`).join('\n');
    throw new UserError(`standards/${file} has no section called "${heading}". Its headings are:\n${list}`);
  }
  return { file, heading: hit.heading, anchor: slugify(hit.heading), text: hit.body };
}

/** Markdown table rows under a section's own text, as objects keyed by the header cells. */
export function parseTable(markdown) {
  const rows = markdown.split('\n').filter((l) => /^\s*\|.*\|\s*$/.test(l));
  if (rows.length < 2) return [];
  const cells = (l) =>
    l
      .trim()
      .replace(/^\|/, '')
      .replace(/\|$/, '')
      .split('|')
      .map((c) => c.trim());
  const header = cells(rows[0]);
  return rows
    .slice(1)
    .filter((l) => !/^\s*\|[\s:|-]+\|\s*$/.test(l))
    .map((l) => {
      const c = cells(l);
      return Object.fromEntries(header.map((h, i) => [h || `col${i}`, c[i] ?? '']));
    });
}

// ---------- list_standards ----------

function summarize(text) {
  const sections = parseSections(text);
  const title = sections.find((s) => s.level === 1)?.heading ?? '';
  // The first prose sentence before the first sub-heading, if any; else the file's main sections.
  const top = sections.find((s) => s.level === 1);
  const prose = (top ? top.ownBody : '')
    .split(/\n\s*\n/)
    .map((p) => p.replace(/\s*\n\s*/g, ' ').trim())
    .find((p) => p && !p.startsWith('|') && !p.startsWith('>') && !p.startsWith('-'));
  if (prose) {
    const sentence = prose.match(/^.+?[.!?](\s|$)/)?.[0].trim() ?? prose;
    const plain = sentence.replace(/\[([^\]]+)\]\([^)]+\)/g, '$1');
    return `${title}: ${plain.length > 200 ? plain.slice(0, 197) + '...' : plain}`;
  }
  const subs = sections.filter((s) => s.level === 2).map((s) => s.heading);
  return subs.length ? `${title}. Sections: ${subs.join(', ')}` : title;
}

export function listStandards(root, env = process.env) {
  return {
    playbookRoot: root,
    playbookVersion: playbookVersion(root, env),
    standards: listStandardFiles(root).map((file) => ({
      file: `standards/${file}`,
      name: file.replace(/\.md$/i, ''),
      summary: summarize(readText(path.join(orgContext(root).stdDir, file))),
    })),
    alsoAvailable: {
      'standards/versions.json': 'Pinned versions and fixed lists (tool get_versions)',
      'templates/project-profile.md': 'Project profile template (tool get_profile_template)',
    },
  };
}

// ---------- find_rule ----------

const STOPWORDS = new Set(
  (
    'a an and are as at be by can do does for from has have how i if in is it its may me must my of on or our should ' +
    'so that the their them then there these this to was we what when where which who why will with you your rule ' +
    'rules say says standard use used using x'
  ).split(' '),
);

// Small, fixed synonym list: each word also searches for the words listed with it.
const SYNONYMS = {
  login: ['sign-in', 'signin', 'sign'],
  logon: ['sign-in'],
  signin: ['sign-in'],
  auth: ['sign-in', 'identity', 'authentication'],
  authentication: ['sign-in', 'identity'],
  sso: ['sign-in', 'okta', 'entra'],
  color: ['colour'],
  colors: ['colour', 'colours'],
  colour: ['color'],
  db: ['sql', 'database'],
  database: ['sql'],
  sql: ['database'],
  secret: ['secrets'],
  password: ['passwords', 'secret'],
  version: ['versions'],
  os: ['operating', 'ubuntu', 'oracle'],
  cert: ['certificate', 'signing'],
  signing: ['sign-file', 'signtool'],
  theme: ['appearance', 'colour'],
  student: ['students'],
  students: ['student'],
  kid: ['students', 'minors'],
  kids: ['students', 'minors'],
  mfa: ['authenticator', 'passkey'],
  backup: ['backups'],
  release: ['releases', 'check-standard'],
  font: ['fonts'],
  cdn: ['cdn', 'no cdn'],
};

export function tokenize(text) {
  return (String(text).toLowerCase().match(/[\p{L}\p{N}][\p{L}\p{N}_.-]*/gu) || [])
    .map((t) => t.replace(/[.-]+$/, ''))
    .filter((t) => t.length >= 2 && !STOPWORDS.has(t));
}

function escapeRe(s) {
  return s.replace(/[.*+?^${}()|[\]\\]/g, '\\$&');
}

function countMatches(haystack, term) {
  const re = new RegExp(`(^|[^\\p{L}\\p{N}])${escapeRe(term)}`, 'gu');
  return (haystack.match(re) || []).length;
}

function sectionOrgs(file, trail, heading) {
  if (file === ORG_FILES.orga) return ['orga'];
  if (file === ORG_FILES.orgb) return ['orgb'];
  const heads = [...trail, heading].join(' / ');
  const orga = /\borg a\b/i.test(heads);
  const orgb = /\borg b\b/i.test(heads);
  if (orga && !orgb) return ['orga'];
  if (orgb && !orga) return ['orgb'];
  return [];
}

function shapeExcluded(file, shape) {
  if (!shape || shape === 'web-and-desktop') return false;
  if (shape === 'desktop') return file === 'shape-web.md';
  if (shape === 'web') return file === 'shape-desktop.md';
  return false;
}

/**
 * Keyword search over every section of standards/*.md. Scores: distinct query words found count most, then how often
 * they appear, with extra weight for words in the heading and for the whole phrase. Sections that belong only to the
 * other organization, or to a shape that doesn't apply, are left out.
 */
export function findRule(root, { query, org, shape, limit = 5 } = {}) {
  const q = String(query ?? '').trim();
  const base = [...new Set(tokenize(q))];
  if (!base.length) throw new UserError('Give a question or some keywords to search for, for example "PHP version".');
  const ctx = orgContext(root);
  if (org && !ctx.owners.includes(org)) throw new UserError(`Owner must be one of: ${ctx.owners.join(', ')}.`);
  if (shape && !SHAPES.includes(shape)) throw new UserError(`Shape must be one of: ${SHAPES.join(', ')}.`);
  const max = Math.min(Math.max(Number(limit) || 5, 1), 20);
  const phrase = q.toLowerCase().replace(/[?!.]+$/, '').trim();

  const results = [];
  for (const file of listStandardFiles(root)) {
    if (file === 'example-stack.md') continue; // a "moved" pointer, not rules
    if (shapeExcluded(file, shape)) continue;
    const sections = parseSections(readText(path.join(ctx.stdDir, file)));
    const titles = Object.fromEntries(sections.filter((s) => s.level === 1).map((s) => [s.heading, true]));
    for (const s of sections) {
      const orgs = ctx.single ? [] : sectionOrgs(file, s.trail, s.heading);
      if (org && orgs.length && !orgs.includes(org)) continue;
      const head = [...s.trail.filter((t) => !titles[t] || s.level > 1), s.heading].join(' ').toLowerCase();
      const body = s.ownBody.toLowerCase();
      if (!body && s.level === 1) continue;
      let distinct = 0;
      let score = 0;
      for (const term of base) {
        const alts = [term, ...(SYNONYMS[term] || [])];
        let best = 0;
        for (const [k, alt] of alts.entries()) {
          const weight = k === 0 ? 1 : 0.6;
          const hits = Math.min(countMatches(body, alt), 5) + 3 * countMatches(head, alt);
          best = Math.max(best, hits * weight);
        }
        if (best > 0) {
          distinct++;
          score += best;
        }
      }
      if (!distinct) continue;
      score += distinct * distinct * 10;
      if (phrase.length > 3 && (body.includes(phrase) || head.includes(phrase))) score += 15;
      if (org && orgs.includes(org)) score *= 1.25;
      results.push({
        file: `standards/${file}`,
        heading: s.heading,
        trail: s.trail,
        cite: `standards/${file}#${slugify(s.heading)}`,
        appliesTo: ctx.single ? [ctx.single.name] : orgs.length ? orgs.map((o) => ORG_NAMES[o]) : ['Org A', 'Org B'],
        score: Math.round(score * 10) / 10,
        matched: `${distinct} of ${base.length} words`,
        text: s.ownBody.length > 2000 ? s.ownBody.slice(0, 1997) + '...' : s.ownBody,
      });
    }
  }
  results.sort((a, b) => b.score - a.score);
  return { query: q, words: base, org: org || null, orgName: org ? ctx.names[org] : null, shape: shape || null, matches: results.slice(0, max) };
}

export function formatFindRule(r) {
  if (!r.matches.length) {
    return `No section of the standard matched "${r.query}". Try other words, or list_standards and read_standard.`;
  }
  const filters = [r.org && `organization ${r.orgName || ORG_NAMES[r.org]}`, r.shape && `shape ${SHAPE_NAMES[r.shape]}`].filter(Boolean);
  const out = [
    `Sections of the standard matching "${r.query}"${filters.length ? ` (${filters.join(', ')})` : ''}, best first.`,
    'Cite the file and heading. The standard files are the source of truth.',
    '',
  ];
  r.matches.forEach((m, i) => {
    const where = [...m.trail, m.heading].join(' > ');
    out.push(`## ${i + 1}. ${m.cite}`);
    out.push(`Heading: ${where}. Applies to: ${m.appliesTo.join(', ')}. Matched ${m.matched}.`);
    out.push('');
    out.push(m.text || '(This heading has no text of its own; read_standard returns its subsections.)');
    out.push('');
  });
  return out.join('\n').trimEnd();
}

// ---------- get_decision_path ----------

function decisionSection(sections, number) {
  return sections.find((s) => s.level === 3 && new RegExp(`^${number}\\.\\s`).test(s.heading));
}

function cleanCell(v) {
  return String(v ?? '')
    .replace(/\[`?([^\]`]+)`?\]\([^)]+\)/g, '$1')
    .replace(/\*\*/g, '')
    .trim();
}

function rowObject(row) {
  return Object.fromEntries(Object.entries(row).map(([k, v]) => [k, cleanCell(v)]));
}

export function needsShapeException(org, shape, ctx = null) {
  if (ctx?.single && org === ctx.single.id) return !ctx.single.shapes.includes(shape);
  if (org === 'orga') return shape === 'web';
  if (org === 'orgb') return shape === 'desktop' || shape === 'web-and-desktop';
  return false;
}

function validateDecisionInput({ org, shape, isProtected, users }, ctx = null) {
  const owners = ctx ? ctx.owners : OWNERS;
  if (!owners.includes(org)) throw new UserError(`Owner must be one of: ${owners.join(', ')}.`);
  if (shape != null && !SHAPES.includes(shape)) throw new UserError(`Shape must be one of: ${SHAPES.join(', ')}.`);
  if (isProtected != null && typeof isProtected !== 'boolean') throw new UserError('"protected" must be true or false.');
  const u = users == null ? null : Array.isArray(users) ? users : [users];
  if (u && u.some((x) => !USERS.includes(x))) throw new UserError(`Who uses it must be some of: ${USERS.join(', ')}.`);
  return u;
}

/** The decision-tree answers from standards/README.md for one project, plus the files that apply. */
export function getDecisionPath(root, input) {
  const { org } = input;
  const ctx = orgContext(root);
  const users = validateDecisionInput(input, ctx);
  if (org === 'personal') return personalDecisionPath(input, users);
  const NAMES = ctx.names;
  const isProtected = input.isProtected ?? null;
  const readme = readText(path.join(ctx.stdDir, 'README.md'));
  const sections = parseSections(readme);
  const changed = (n) =>
    new UserError(
      `The decision tree in standards/README.md no longer has the expected step ${n} table. Read standards/README.md directly.`,
    );

  // 1. Organization
  const s1 = decisionSection(sections, 1);
  if (!s1) throw changed(1);
  const orgRow = parseTable(s1.ownBody).find((r) => new RegExp(escapeRe(ctx.single ? NAMES[org] : NAMES[org].split(' ')[0]), 'i').test(Object.values(r)[0]));
  if (!orgRow) throw changed(1);
  const orgAnswer = rowObject(orgRow);
  const defaultShapeText = (orgAnswer['Default app shape'] || '').toLowerCase();
  const defaultShape = ctx.single ? ctx.single.defaultShape : /desktop/.test(defaultShapeText) ? 'desktop' : /web/.test(defaultShapeText) ? 'web' : null;
  const exceptionRule = s1.ownBody
    .split('\n')
    .find((l) => /exception/i.test(l) && !l.startsWith('|'))
    ?.replace(/\s*\(see[^)]*\)/i, '')
    .trim();

  // 2. Shape
  const shape = input.shape || defaultShape;
  const s2 = decisionSection(sections, 2);
  if (!s2) throw changed(2);
  const shapeRow = parseTable(s2.ownBody).find((r) => SHAPE_ROW_PATTERNS[shape]?.test(cleanCell(Object.values(r)[0])));
  // An organization playbook lists only its own shapes; any other shape is an exception, not a broken table.
  if (!shapeRow && !ctx.single) throw changed(2);
  const exception = needsShapeException(org, shape, ctx);

  // 3. Sign-in
  const s3 = decisionSection(sections, 3);
  if (!s3) throw changed(3);
  const signRow = parseTable(s3.ownBody).find((r) => new RegExp(`^${escapeRe(NAMES[org])}$`, 'i').test(Object.values(r)[0]));
  if (!signRow) throw changed(3);
  const signIn = {
    protected: isProtected,
    definition: cleanCell(s3.ownBody.split('\n').find((l) => /protected/i.test(l) && !l.startsWith('|'))),
  };
  if (isProtected === false) {
    signIn.answer = 'Public: nobody signs in. A public app never connects to a directory or identity provider.';
    if (org === 'orgb') signIn.answer += " It never touches the portal's session or Active Directory.";
  } else {
    signIn.answer = rowObject(signRow);
    if (isProtected == null) {
      signIn.note = 'Protected or public was not given. check-standard uses the stricter reading (protected) until the profile answers it.';
    }
  }

  // 4. UI kit
  const s4 = decisionSection(sections, 4);
  if (!s4) throw changed(4);
  const kitRows = parseTable(s4.ownBody).map(rowObject);
  const parts = shape === 'web' ? [/^web/i] : shape === 'desktop' ? [/^desktop/i] : [/^web/i, /^desktop/i];
  const uiKit = kitRows.filter((r) => parts.some((p) => p.test(Object.values(r)[0])));

  // 5. Servers
  const s5 = decisionSection(sections, 5);
  const servers = s5 ? cleanCell(s5.ownBody.replace(/\s*\n\s*/g, ' ')) : 'See standards/server-baseline.md.';

  // Notes from the rules that depend on who uses it
  const notes = [];
  const students = users ? users.includes('students') : null;
  if (org === 'orga') {
    if (students !== false) {
      notes.push(
        `${students ? 'Students use it' : 'Who uses it was not given (stricter reading: students use it)'}: the Org A student-safety rules and student font rule apply (standards/org-a.md, "Org A-only rules"). Any change to a student screen goes through the plan-first gate.`,
      );
    }
    if (shape !== 'desktop' && users && users.some((u) => u !== 'staff')) {
      notes.push('The web side of an Org A desktop app is for staff only (standards/shape-web-desktop.md, "Rules").');
    }
  }
  if (org === 'orgb' && isProtected !== false) {
    notes.push('Protected Org B apps deny restricted users (usertype restricted_user) and give admins full access (standards/identity.md, "Org B").');
  }
  if (ctx.single && Array.isArray(ctx.single.notes)) notes.push(...ctx.single.notes);
  if (exception) {
    notes.push(
      `${SHAPE_NAMES[shape]} is not a default shape for ${NAMES[org]}: it needs a written exception decision in .ai/decisions/, approved by the owner before any code (standards/README.md, "Exceptions").`,
    );
  }

  // Files that apply, and what a chat-only tool should be given
  const shapeFiles = SHAPE_FILES[shape].map((f) => `standards/${f}`);
  const files = [
    { file: 'standards/README.md', why: 'The decision tree, rules for every project, overrides, new-project checklist, exceptions' },
    { file: `standards/${ctx.files[org]}`, why: `${NAMES[org]} defaults and organization-only rules` },
    ...shapeFiles.map((f) => ({ file: f, why: 'Shape: stack, layout and rules' })),
  ];
  if (!shapeFiles.includes('standards/shape-web-desktop.md')) {
    files.push({ file: 'standards/shape-web-desktop.md', why: 'AI-assisted workflow and engineering conventions (every project)' });
  }
  if (isProtected !== false) files.push({ file: 'standards/identity.md', why: 'Sign-in for protected apps' });
  files.push({ file: 'standards/ui-appearance.md', why: 'UI kit, Tabler, approved colours and fonts' });
  files.push({
    file: 'standards/server-baseline.md',
    why: shape === 'desktop' ? 'Only if the app has a server side (an upload API or staff site)' : 'Every web server',
  });
  files.push({ file: 'standards/versions.json', why: 'Pinned versions (the PHP rule and colours are read from here)' });
  files.push({ file: 'templates/project-profile.md', why: 'Fill in as .ai/decisions/project-profile.md' });
  files.push({ file: 'decisions/tool-roles.md', why: 'Which tool does what' });

  // An organization playbook may not have every example file; list only the standards it has.
  const present = new Set(listStandardFiles(root));
  const shown = files.filter((f) => !f.file.startsWith('standards/') || f.file === 'standards/versions.json' || present.has(f.file.slice(10)));

  return {
    organization: { answer: NAMES[org], fromStandard: orgAnswer },
    shape: {
      answer: SHAPE_NAMES[shape],
      given: Boolean(input.shape),
      default: defaultShape ? SHAPE_NAMES[defaultShape] : null,
      fromStandard: shapeRow ? rowObject(shapeRow) : null,
      needsException: exception,
      exceptionRule: exceptionRule ? cleanCell(exceptionRule) : null,
    },
    signIn,
    uiKit,
    servers,
    whoUsesIt: users,
    notes,
    files: shown,
    chatToolFiles: shown.map((f) => f.file),
    source: 'standards/README.md#the-decision-tree',
  };
}

/** A personal project has no organization standard: the core rules, the stack files and the checklists apply. */
function personalDecisionPath(input, users) {
  const files = [
    { file: 'core/RULES.md', why: 'The rules every agent follows in every project' },
    { file: 'decisions/platform-choice.md', why: 'Tauri or plain web' },
    { file: 'decisions/tool-roles.md', why: 'Which tool does what, and running with fewer tools' },
    { file: 'core/web-security.md', why: 'Web servers, secrets and sign-in' },
    { file: 'standards/ui-appearance.md', why: 'Optional: UI kit and appearance rules, or your own kit' },
    { file: 'checklists/security.md', why: 'The security check before every pull request or version build' },
    { file: 'templates/project-profile.md', why: 'Fill in as .ai/decisions/project-profile.md, with Owning organization: Personal' },
  ];
  return {
    organization: { answer: 'Personal', fromStandard: null },
    shape: { answer: input.shape ? SHAPE_NAMES[input.shape] : null, given: Boolean(input.shape), needsException: false },
    whoUsesIt: users,
    notes: [
      'No organization standard applies, so the decision tree in standards/README.md is not answered. Choose the stack from stacks/ and decisions/platform-choice.md.',
      'check-standard runs its general checks for a personal project and skips the organization-specific ones.',
    ],
    files,
    chatToolFiles: files.map((f) => f.file),
    source: 'core/RULES.md',
  };
}

// ---------- get_profile_template ----------

function orgDefaults(root, org) {
  const text = readText(path.join(root, 'standards', ORG_FILES[org]));
  const sec = parseSections(text).find((s) => /^defaults$/i.test(s.heading));
  const rows = sec ? parseTable(sec.ownBody) : [];
  const get = (re) => {
    const r = rows.find((row) => re.test(Object.values(row)[0]));
    return r ? cleanCell(Object.values(r)[1]) : null;
  };
  return {
    serverOs: get(/^server os$/i),
    database: get(/^database$/i),
    signIn: get(/^sign-in/i),
    backups: get(/backups/i),
    secrets: get(/^secrets$/i),
  };
}

/**
 * The project profile template, as written, or pre-filled with the organization and shape defaults from the standard.
 * Rows the standard can't answer keep REPLACE so check-standard flags them.
 */
export function getProfileTemplate(root, input = {}) {
  const template = readProfileTemplate(root);
  const { org } = input;
  if (!org) {
    if (input.shape || input.isProtected != null || input.users) {
      throw new UserError('Give the owner (orga, orgb or personal) to pre-fill the template.');
    }
    return { prefilled: false, text: template };
  }
  const ctx = orgContext(root);
  const users = validateDecisionInput(input, ctx);
  if (ctx.single) return fillProfile(template, orgAnswers(root, ctx, input, users), [`standards/${ctx.files[org]}`, 'standards/versions.json', 'standards/README.md']);
  if (org === 'personal') return fillProfile(template, personalAnswers(root, input, users), ['standards/versions.json']);
  const shape = input.shape || (org === 'orga' ? 'desktop' : 'web');
  const isProtected = input.isProtected ?? null;
  const { json: v } = readVersions(root);
  const d = orgDefaults(root, org);
  const R = 'REPLACE';
  const hasWeb = shape !== 'desktop';
  const hasDesktop = shape !== 'web';
  const os = v.serverOs?.[org];
  const tablerLine = v.tabler ? `${v.tabler.version} from ${v.tabler.fork}${v.tabler.forkCommit ? `, commit ${v.tabler.forkCommit}` : ''}` : R;
  const php = v.php ? `${R} (${v.php.minimum} or later; newest release in versions.json: ${v.php.newestRelease})` : R;

  const answers = {
    'Project name': R,
    'What it does (one sentence)': R,
    'Owning organization': ORG_NAMES[org],
    'App shape': SHAPE_NAMES[shape] + (needsShapeException(org, shape) ? ` (exception: ${R} with a link to the approved decision)` : ''),
    'Who uses it': users ? users.map((u) => u[0].toUpperCase() + u.slice(1)).join(', ') : R,
    'Protected or public': isProtected == null ? R : isProtected ? 'Protected' : 'Public',
  };
  if (isProtected === false) {
    answers['Sign-in provider now'] = 'None';
    answers['Sign-in provider later'] = 'None (public app)';
    answers.Roles = 'None (public app)';
  } else if (org === 'orga') {
    answers['Sign-in provider now'] = isProtected ? `Kanidm (${R} if already registered in Entra ID)` : R;
    answers['Sign-in provider later'] = isProtected ? 'Entra ID, when IT approves the app registration' : R;
    answers.Roles = isProtected ? 'viewer, technician, admin' : R;
  } else {
    answers['Sign-in provider now'] = isProtected ? 'Behind the portal (Org B)' : R;
    answers['Sign-in provider later'] = isProtected ? 'Behind the portal (the app does not change when the portal changes how it signs people in)' : R;
    answers.Roles = isProtected ? `admin (full access), editor, viewer per app, plus communities; restricted users denied. editor and viewer may: ${R}` : R;
  }
  answers['UI kit'] = hasDesktop
    ? `${R}: Tabler in Tauri, shared/ui, or your own kit (standards/ui-appearance.md, "Using your own UI kit")`
    : 'Tabler, or your own kit (standards/ui-appearance.md, "Using your own UI kit")';
  answers['UI kit version and source'] = hasWeb ? `Tabler ${tablerLine}, or your kit's version and source` : `${R} (Tabler in Tauri: ${tablerLine}; your own kit: its version and source)`;
  answers['Server OS'] = os ? `${os.name} ${os.version}` + (hasWeb ? '' : ` (if it has a server side; else n/a)`) : d.serverOs || R;
  answers['PHP version'] = hasWeb ? php : `${php} or n/a if there is no server side`;
  answers['SQL Server version, edition and host'] =
    `SQL Server ${v.sqlServer || ''}, ${R} edition (Express for pilots and small apps, Standard for production), ` +
    (org === 'orgb' ? `on a Windows Server host: ${R}` : `on Ubuntu: ${R}`);
  answers['Test site and production site'] = hasWeb ? R : `${R} or n/a`;
  answers['Secrets location'] = org === 'orgb' ? `${R} (outside every web root, readable only by the service account)` : `${R} (root-only files, mode 600)`;
  answers['Backups and monitoring'] = org === 'orga' ? 'Required (Org A)' : 'Other team (Org B)';
  answers['Data inventory'] = R;
  answers.Exceptions = needsShapeException(org, shape) ? R : 'None';
  answers['Profile written'] = `${R}: YYYY-MM-DD by ${R}`;

  return fillProfile(template, answers, [`standards/${ORG_FILES[org]}`, 'standards/versions.json', 'standards/README.md']);
}

/**
 * An organization playbook: the answers the generic rules and versions.json can give, then the organization's own
 * defaults from org/org.json (profileDefaults, plus profileDefaultsProtected or profileDefaultsPublic). The rest stays
 * REPLACE.
 */
function orgAnswers(root, ctx, input, users) {
  const R = 'REPLACE';
  const o = ctx.single;
  const { json: v } = readVersions(root);
  const shape = input.shape || o.defaultShape;
  const isProtected = input.isProtected ?? null;
  const hasWeb = shape !== 'desktop';
  const os = v.serverOs?.[o.id];
  const php = v.php ? `${R} (${v.php.minimum} or later; newest release in versions.json: ${v.php.newestRelease})` : R;
  const exception = needsShapeException(o.id, shape, ctx);
  const answers = {
    'Project name': R,
    'What it does (one sentence)': R,
    'Owning organization': o.name,
    'App shape': SHAPE_NAMES[shape] + (exception ? ` (exception: ${R} with a link to the approved decision)` : ''),
    'Who uses it': users ? users.map((u) => u[0].toUpperCase() + u.slice(1)).join(', ') : R,
    'Protected or public': isProtected == null ? R : isProtected ? 'Protected' : 'Public',
    'Server OS': os ? `${os.name} ${os.version}` : R,
    'PHP version': hasWeb ? php : `${php} or n/a if there is no server side`,
    Exceptions: exception ? R : 'None',
    'Profile written': `${R}: YYYY-MM-DD by ${R}`,
  };
  const extra = isProtected === true ? o.profileDefaultsProtected : isProtected === false ? o.profileDefaultsPublic : null;
  return { ...answers, ...(o.profileDefaults || {}), ...(extra || {}) };
}

/** A personal project: only what the core rules and versions.json can answer; the rest stays REPLACE. */
function personalAnswers(root, input, users) {
  const R = 'REPLACE';
  const { json: v } = readVersions(root);
  const isProtected = input.isProtected ?? null;
  const shape = input.shape || null;
  const hasWeb = shape !== 'desktop';
  const php = v.php ? `${R} (${v.php.minimum} or later; newest release in versions.json: ${v.php.newestRelease})` : R;
  return {
    'Project name': R,
    'What it does (one sentence)': R,
    'Owning organization': 'Personal',
    'App shape': shape ? SHAPE_NAMES[shape] : R,
    'Who uses it': users ? users.map((u) => u[0].toUpperCase() + u.slice(1)).join(', ') : R,
    'Protected or public': isProtected == null ? R : isProtected ? 'Protected' : 'Public',
    'Sign-in provider now': isProtected === false ? 'None' : R,
    'Sign-in provider later': isProtected === false ? 'None (public app)' : R,
    Roles: isProtected === false ? 'None (public app)' : R,
    'UI kit': `${R}: Tabler, or your own kit (standards/ui-appearance.md, "Using your own UI kit")`,
    'UI kit version and source': R,
    'Server OS': hasWeb ? R : `${R} or n/a`,
    'PHP version': hasWeb ? `${php} if the app uses PHP; else n/a` : 'n/a',
    'SQL Server version, edition and host': `${R}: the database, or n/a`,
    'Test site and production site': hasWeb ? R : `${R} or n/a`,
    'Secrets location': `${R} (outside every web root, never in Git)`,
    'Backups and monitoring': R,
    'Data inventory': R,
    Exceptions: 'None',
    'Profile written': `${R}: YYYY-MM-DD by ${R}`,
  };
}

/** Fill the template's Answer column from answers, keeping rows it has no answer for. */
function fillProfile(template, answers, defaultsFrom) {
  const lines = template.split('\n');
  const filled = lines.map((line) => {
    const m = line.match(/^\|\s*([^|]+?)\s*\|([^|]*)\|(.*)$/);
    if (!m) return line;
    const key = m[1].trim();
    if (!(key in answers)) return line;
    return `| ${key} | ${answers[key]} |${m[3]}`;
  });
  const unknownRows = lines
    .map((l) => l.match(/^\|\s*([^|]+?)\s*\|/))
    .filter(Boolean)
    .map((m) => m[1].trim())
    .filter((k) => !(k in answers) && k !== 'Question' && !/^-+$/.test(k) && !/^[:-]+$/.test(k));
  return {
    prefilled: true,
    defaultsFrom,
    note:
      'Save as .ai/decisions/project-profile.md. Replace every REPLACE before a release: check-standard FAILs on them (WARN with -Template).',
    unknownRows,
    text: filled.join('\n'),
  };
}

// ---------- run_check_standard ----------

const MAX_TIMEOUT_MS = 600000;
let checkRunning = false;

/** Where PowerShell 7 is installed by the usual methods, checked in order before falling back to PATH. */
export function powershellCandidates(env = process.env, platform = process.platform) {
  if (platform === 'win32') {
    const programFiles = env.ProgramFiles || env.PROGRAMFILES || 'C:\\Program Files';
    const local = env.LOCALAPPDATA || path.join(os.homedir(), 'AppData', 'Local');
    return [
      path.join(programFiles, 'PowerShell', '7', 'pwsh.exe'), // MSI and winget
      path.join(local, 'Microsoft', 'WindowsApps', 'pwsh.exe'), // Microsoft Store
      path.join(os.homedir(), 'scoop', 'shims', 'pwsh.exe'), // Scoop
    ];
  }
  // GUI MCP clients on macOS (and some Linux desktops) start with a short PATH that leaves these out.
  return [
    '/opt/homebrew/bin/pwsh', // Homebrew, Apple silicon
    '/usr/local/bin/pwsh', // Homebrew on Intel, Microsoft's .pkg
    '/usr/bin/pwsh', // Linux packages
    '/snap/bin/pwsh', // Ubuntu snap
    '/opt/microsoft/powershell/7/pwsh',
  ];
}

/**
 * The PowerShell that runs the playbook scripts: PLAYBOOK_POWERSHELL if set; else PowerShell 7 at a known install path
 * (no PATH or current-folder lookup); on Windows, then Windows PowerShell by its full System32 path; elsewhere `pwsh`
 * from PATH.
 */
export function powershellCommand(env = process.env, exists = fs.existsSync, platform = process.platform) {
  if (env.PLAYBOOK_POWERSHELL && env.PLAYBOOK_POWERSHELL.trim()) return env.PLAYBOOK_POWERSHELL.trim();
  const found = powershellCandidates(env, platform).find((p) => exists(p));
  if (found) return found;
  if (platform !== 'win32') return 'pwsh';
  const sysRoot = env.SystemRoot || env.SYSTEMROOT || env.windir || env.WINDIR || 'C:\\Windows';
  return path.join(sysRoot, 'System32', 'WindowsPowerShell', 'v1.0', 'powershell.exe');
}

const EXAMPLE_TARGET = path.join(os.homedir(), 'github', 'my-project');

/**
 * A leading ~ means the home folder on every OS, so ~/github/my-project works everywhere. ~\ is accepted on Windows
 * only: elsewhere a backslash is an ordinary character in a file name.
 */
export function expandHome(raw) {
  if (raw === '~') return os.homedir();
  if (raw.startsWith('~/') || (process.platform === 'win32' && raw.startsWith('~\\'))) return path.join(os.homedir(), raw.slice(2));
  return raw;
}

export function validateTarget(target) {
  const raw = expandHome(String(target ?? '').trim());
  if (!raw) throw new UserError(`Give the project folder to check, as a full path, for example ${EXAMPLE_TARGET}.`);
  if (raw.length > 1000 || raw.includes('\0') || /[\r\n]/.test(raw)) {
    throw new UserError('The project folder path is too long or contains characters a path cannot have.');
  }
  if (process.platform === 'win32') {
    // Network (UNC) and device paths are refused: even looking one up can make Windows contact another machine.
    if (/^[\\/]{2}/.test(raw)) {
      throw new UserError(`Network and device paths (starting with \\\\) are not accepted. Give a folder on this PC, for example ${EXAMPLE_TARGET}.`);
    }
    if (!/^[A-Za-z]:[\\/]/.test(raw)) {
      throw new UserError(`"${raw}" is not a full path. Give the whole path with its drive letter, for example ${EXAMPLE_TARGET}.`);
    }
    if (raw.indexOf(':', 2) !== -1) throw new UserError('The project folder path has a ":" after the drive letter, which a folder name cannot have.');
  } else if (!path.isAbsolute(raw)) {
    throw new UserError(`"${raw}" is not a full path. Give the whole path, for example ${EXAMPLE_TARGET}.`);
  }
  const full = path.resolve(raw);
  if (path.parse(full).root === full) {
    const what = process.platform === 'win32' ? 'a whole drive' : 'the root of the file system';
    throw new UserError(`${full} is ${what}. Give the project folder.`);
  }
  let st;
  try {
    st = fs.statSync(full);
  } catch (err) {
    if (err && (err.code === 'EACCES' || err.code === 'EPERM')) throw new UserError(`This server is not allowed to read ${full}.`);
    throw new UserError(`The folder ${full} does not exist (or this server cannot see it).`);
  }
  if (!st.isDirectory()) throw new UserError(`${full} is a file, not a folder. Give the project folder.`);
  return full;
}

function parseCheckJson(stdout) {
  const s = stdout.replace(/^\uFEFF/, '').trim();
  const tryParse = (t) => {
    try {
      return JSON.parse(t);
    } catch {
      return null;
    }
  };
  // check-standard -Json prints only the JSON object; fall back to the outermost braces if PowerShell added a line.
  let report = tryParse(s);
  if (!report) {
    const start = s.indexOf('{');
    const end = s.lastIndexOf('}');
    if (start >= 0 && end > start) report = tryParse(s.slice(start, end + 1));
  }
  if (!report || typeof report !== 'object' || report.tool !== 'check-standard' || typeof report.counts !== 'object') return null;
  if (report.checks == null) report.checks = [];
  else if (!Array.isArray(report.checks)) report.checks = [report.checks];
  return report;
}

function lineOf(x) {
  return `- ${x.id}: ${x.message}${x.file ? ` [${x.file}]` : ''}`;
}

export function summarizeCheck(report) {
  const c = report.counts || {};
  const checks = Array.isArray(report.checks) ? report.checks : [];
  const fails = checks.filter((x) => x && x.status === 'FAIL');
  const accepted = checks.filter((x) => x && x.status === 'ACCEPTED');
  const counts = { PASS: c.PASS ?? 0, WARN: c.WARN ?? 0, FAIL: c.FAIL ?? 0, SKIP: c.SKIP ?? 0, ACCEPTED: c.ACCEPTED ?? accepted.length };
  const lines = [
    `check-standard: ${report.result} (${counts.PASS} pass, ${counts.WARN} warn, ${counts.FAIL} fail, ${counts.SKIP} skip, ${counts.ACCEPTED} accepted)`,
    `Target: ${report.target}. Mode: ${report.template ? 'template' : 'release'}. Playbook ${report.playbookVersion}.`,
  ];
  if (fails.length) {
    lines.push('FAIL lines:');
    for (const f of fails) lines.push(lineOf(f));
  } else {
    lines.push('No FAIL lines.');
  }
  if (accepted.length) {
    lines.push('ACCEPTED lines (covered by an exception file; they do not fail the check):');
    for (const a of accepted) {
      const how = a.kind === 'later' ? `later, until ${a.until ?? '?'}` : 'accepted';
      lines.push(`${lineOf(a)} (was ${a.originalStatus ?? '?'}; ${how}; ${a.exception ?? '?'}, review by ${a.reviewBy ?? '?'})`);
    }
  }
  return { text: lines.join('\n'), counts, fails, accepted };
}

/** Stop a process and everything it started (killing PowerShell alone leaves git running). */
function killTree(child, env) {
  if (process.platform === 'win32' && Number.isInteger(child.pid)) {
    const sysRoot = env.SystemRoot || env.SYSTEMROOT || 'C:\\Windows';
    execFile(path.join(sysRoot, 'System32', 'taskkill.exe'), ['/PID', String(child.pid), '/T', '/F'], { windowsHide: true }, () => {
      child.kill('SIGKILL');
    });
  } else if (Number.isInteger(child.pid)) {
    // The child leads its own process group (detached below), so -pid stops it and everything it started (git).
    try {
      process.kill(-child.pid, 'SIGKILL');
    } catch {
      child.kill('SIGKILL');
    }
  } else {
    child.kill('SIGKILL');
  }
}

/**
 * Run one of the playbook's PowerShell scripts (scripts/<name>.ps1) against a project folder (powershellCommand).
 * Arguments go in an array (no shell), the target must be an existing folder, one run at a time (check-standard and
 * retrofit-plan share the lock), and the run is stopped after timeoutMs. Resolves with { stdout, stderr, exitCode, folder }.
 */
async function runPlaybookScript(root, { name, target, extraArgs = [], timeoutMs, env = process.env }) {
  const folder = validateTarget(target);
  const script = path.join(root, 'scripts', `${name}.ps1`);
  let scriptOk = false;
  try {
    scriptOk = fs.lstatSync(script).isFile();
  } catch {
    scriptOk = false;
  }
  if (!scriptOk) throw new UserError(`scripts/${name}.ps1 is missing from the playbook.`);
  const asked = Number(timeoutMs || env.PLAYBOOK_CHECK_TIMEOUT_MS);
  const limit = Number.isFinite(asked) && asked > 0 ? Math.min(Math.floor(asked), MAX_TIMEOUT_MS) || 1 : 180000;
  const exe = powershellCommand(env);
  const args = ['-NoProfile', '-NonInteractive', '-ExecutionPolicy', 'Bypass', '-File', script, '-Target', folder, ...extraArgs];
  // Some MCP clients start servers with a trimmed environment. Without PATHEXT, PowerShell cannot find git.exe, and
  // check-standard's git-based checks quietly change, so put the Windows default back when it is missing.
  const childEnv = { ...env };
  if (process.platform === 'win32' && !Object.keys(childEnv).some((k) => k.toUpperCase() === 'PATHEXT')) {
    childEnv.PATHEXT = '.COM;.EXE;.BAT;.CMD;.VBS;.VBE;.JS;.JSE;.WSF;.WSH;.MSC';
  }

  if (checkRunning) throw new UserError(`check-standard or retrofit-plan is already running for another request. Try again when it finishes.`);
  checkRunning = true;
  try {
    return await new Promise((resolve, reject) => {
      let timedOut = false;
      const child = execFile(
        exe,
        args,
        // detached off Windows: a process group of its own, so killTree can stop the whole tree.
        { env: childEnv, maxBuffer: 32 * 1024 * 1024, windowsHide: true, encoding: 'utf8', shell: false, detached: process.platform !== 'win32' },
        (err, stdout, stderr) => {
          clearTimeout(timer);
          if (timedOut) {
            return reject(new UserError(`${name} did not finish within ${Math.max(1, Math.round(limit / 1000))} seconds and was stopped. Run it by hand to see where it stalls.`));
          }
          if (err && err.code === 'ENOENT') {
            return reject(new UserError(`PowerShell (${exe}) is not available here, so ${name} cannot run. Run it by hand: scripts/${name}.ps1 -Target ${folder}`));
          }
          if (err && err.code === 'ERR_CHILD_PROCESS_STDIO_MAXBUFFER') {
            return reject(new UserError(`${name} printed more than 32 MB, so its output was not read. Run it by hand.`));
          }
          if (err && typeof err.code === 'string') {
            return reject(new UserError(`PowerShell (${exe}) could not be started, so ${name} did not run.`));
          }
          if (err && typeof err.code !== 'number') {
            // Stopped by a signal, or failed in a way that left no exit code: never treat partial output as a result.
            return reject(new UserError(`${name} stopped before it finished, so its output was not used. Run it by hand.`));
          }
          resolve({ stdout: stdout || '', stderr: stderr || '', exitCode: typeof err?.code === 'number' ? err.code : 0, folder });
        },
      );
      const timer = setTimeout(() => {
        timedOut = true;
        killTree(child, env);
      }, limit);
    });
  } finally {
    checkRunning = false;
  }
}

/** Run scripts/check-standard.ps1 -Target <folder> -Json [-Template] and return the parsed report and a summary. */
/** Reference folders as one comma-separated argument (powershell -File passes each argument as a single string). */
function referenceArgs(reference) {
  const list = (Array.isArray(reference) ? reference : [])
    .map((r) => String(r).trim())
    .filter(Boolean);
  if (list.length === 0) return [];
  if (list.length > 50 || list.some((r) => r.length > 260 || /[,;"\r\n]/.test(r))) {
    throw new UserError('reference must be up to 50 relative folder paths, without commas, semicolons or quotes.');
  }
  return ['-Reference', list.join(',')];
}

export async function runCheckStandard(root, { target, template = false, reference = [], timeoutMs, env = process.env } = {}) {
  const extraArgs = ['-Json', ...referenceArgs(reference)];
  if (template) extraArgs.push('-Template');
  const { stdout, exitCode, folder } = await runPlaybookScript(root, { name: 'check-standard', target, extraArgs, timeoutMs, env });
  let report;
  try {
    report = parseCheckJson(stdout);
  } catch {
    throw new UserError('check-standard returned a report this server could not read. Run it by hand.');
  }
  if (!report) throw new UserError(`check-standard did not return a report. Run it by hand: scripts/check-standard.ps1 -Target ${folder}`);
  return { report, summary: summarizeCheck(report), exitCode };
}

/**
 * Run scripts/retrofit-plan.ps1 -Target <folder> -Stdout [-Template] and return the plan's Markdown. -Stdout makes the
 * script print the plan and write no file, so this never changes the project.
 */
export async function getRetrofitPlan(root, { target, template = false, reference = [], timeoutMs, env = process.env } = {}) {
  const extraArgs = ['-Stdout', ...referenceArgs(reference)];
  if (template) extraArgs.push('-Template');
  const { stdout, stderr, exitCode, folder } = await runPlaybookScript(root, { name: 'retrofit-plan', target, extraArgs, timeoutMs, env });
  const markdown = stdout.replace(/^\uFEFF/, '').replace(/\r\n/g, '\n').trim();
  if (exitCode !== 0 || !markdown.startsWith('# Retrofit plan')) {
    // retrofit-plan.ps1 writes one plain "retrofit-plan: ..." sentence to stderr when it cannot make the plan.
    const said = (stderr || '').split(/\r?\n/).find((l) => l.startsWith('retrofit-plan: '));
    const why = said ? ` It said: ${said.slice('retrofit-plan: '.length).slice(0, 300)}` : '';
    throw new UserError(`retrofit-plan could not make a plan.${why} Run it by hand: scripts/retrofit-plan.ps1 -Target "${folder}" -Stdout`);
  }
  return { markdown: `${markdown}\n`, exitCode };
}
