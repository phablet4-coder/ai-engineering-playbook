// Unit tests for lib/playbook.js. Run: npm test (from the mcp folder).
import assert from 'node:assert/strict';
import { execFileSync } from 'node:child_process';
import fs from 'node:fs';
import os from 'node:os';
import path from 'node:path';
import { test } from 'node:test';
import { fileURLToPath } from 'node:url';
import {
  UserError,
  findPlaybookRoot,
  parseSections,
  playbookVersion,
  powershellCommand,
  resolveStandardName,
  runCheckStandard,
  slugify,
  summarizeCheck,
  validateTarget,
} from '../lib/playbook.js';

// These tests use the example organizations. In an organization playbook (org/org.json) they still read the playbook as
// the base does; the organization test below turns that off for its own folder.
process.env.PLAYBOOK_IGNORE_ORG = '1';

const ROOT = path.resolve(path.dirname(fileURLToPath(import.meta.url)), '..', '..');

test('findPlaybookRoot: relative to the server by default, PLAYBOOK_ROOT overrides, bad override is a plain error', () => {
  assert.equal(findPlaybookRoot({}), ROOT);
  assert.equal(findPlaybookRoot({ PLAYBOOK_ROOT: ROOT }), ROOT);
  assert.throws(() => findPlaybookRoot({ PLAYBOOK_ROOT: os.tmpdir() }), UserError);
});

test('playbookVersion: PLAYBOOK_VERSION wins', () => {
  assert.equal(playbookVersion(ROOT, { PLAYBOOK_VERSION: 'v9.9' }), 'v9.9');
});

test('resolveStandardName: only names in the listing', () => {
  assert.equal(resolveStandardName(ROOT, 'org-b'), 'org-b.md');
  assert.equal(resolveStandardName(ROOT, 'standards/Org-B.md'), 'org-b.md');
  for (const bad of ['../../secret', '..', 'a/b', 'a\\b', 'x\0', '', 'versions.json']) {
    assert.throws(() => resolveStandardName(ROOT, bad), UserError, JSON.stringify(bad));
  }
});

test('parseSections: ignores headings in code fences and nests subsections', () => {
  const s = parseSections('# T\n\nintro\n\n## A\n\n```\n# not a heading\n```\n\n### A1\n\ntext\n\n## B\n');
  assert.deepEqual(
    s.map((x) => x.heading),
    ['T', 'A', 'A1', 'B'],
  );
  assert.match(s[1].body, /### A1/);
  assert.deepEqual(s[2].trail, ['T', 'A']);
  assert.equal(slugify('Appearance: who controls what'), 'appearance-who-controls-what');
});

test('validateTarget: full path to an existing folder only', () => {
  assert.equal(validateTarget(ROOT), ROOT);
  assert.throws(() => validateTarget('relative\\path'), UserError);
  assert.throws(() => validateTarget(path.join(ROOT, 'README.md')), /is a file/);
  assert.throws(() => validateTarget(path.join(ROOT, 'no-such-folder-xyz')), /does not exist/);
  assert.throws(() => validateTarget(`${ROOT}\n-Template`), UserError);
  if (process.platform === 'win32') {
    assert.throws(() => validateTarget('\\\\server\\share\\project'), /Network/);
    assert.throws(() => validateTarget('//server/share/project'), /Network/);
    assert.throws(() => validateTarget('\\GitHub\\project'), /drive letter/);
    assert.throws(() => validateTarget('C:\\'), /whole drive/);
    assert.throws(() => validateTarget(`${ROOT}::$INDEX_ALLOCATION`), /":"/);
  }
});

test('validateTarget: a leading ~ is the home folder', () => {
  const home = os.homedir();
  assert.equal(validateTarget('~'), home);
  const rel = path.relative(home, ROOT);
  if (rel && !rel.startsWith('..') && !path.isAbsolute(rel)) {
    assert.equal(validateTarget(`~/${rel.split(path.sep).join('/')}`), ROOT);
  }
  assert.throws(() => validateTarget('~/no-such-folder-xyz'), /does not exist/);
});

test('powershellCommand: the override, then PowerShell 7, then the platform default', () => {
  assert.equal(powershellCommand({ PLAYBOOK_POWERSHELL: ' /opt/pwsh ' }), '/opt/pwsh');
  if (process.platform === 'win32') {
    const env = { ProgramFiles: 'D:\\PF', SystemRoot: 'D:\\Win', LOCALAPPDATA: 'D:\\Local' };
    assert.equal(powershellCommand(env, () => true, 'win32'), path.join('D:\\PF', 'PowerShell', '7', 'pwsh.exe'));
    const store = path.join('D:\\Local', 'Microsoft', 'WindowsApps', 'pwsh.exe');
    assert.equal(powershellCommand(env, (p) => p === store, 'win32'), store);
    assert.equal(powershellCommand(env, () => false, 'win32'), path.join('D:\\Win', 'System32', 'WindowsPowerShell', 'v1.0', 'powershell.exe'));
  }
  // macOS GUI clients have a short PATH: Homebrew's pwsh is found by its full path, else PATH is the last resort.
  assert.equal(powershellCommand({}, (p) => p === '/opt/homebrew/bin/pwsh', 'darwin'), '/opt/homebrew/bin/pwsh');
  assert.equal(powershellCommand({}, (p) => p === '/snap/bin/pwsh', 'linux'), '/snap/bin/pwsh');
  assert.equal(powershellCommand({}, () => false, 'darwin'), 'pwsh');
});

test('findPlaybookRoot: PLAYBOOK_ROOT may start with ~', () => {
  const home = os.homedir();
  const rel = path.relative(home, ROOT);
  if (rel && !rel.startsWith('..') && !path.isAbsolute(rel)) {
    assert.equal(findPlaybookRoot({ PLAYBOOK_ROOT: `~/${rel.split(path.sep).join('/')}` }), ROOT);
  }
});

function powershellAvailable() {
  try {
    execFileSync(powershellCommand(), ['-NoProfile', '-Command', 'exit 0'], {
      stdio: 'ignore',
      timeout: 30000,
      windowsHide: true,
    });
    return true;
  } catch {
    return false;
  }
}

test('runCheckStandard: stops at the timeout with a plain message', { skip: !powershellAvailable() && 'PowerShell not available' }, async () => {
  const dir = fs.mkdtempSync(path.join(os.tmpdir(), 'playbook-mcp-'));
  try {
    await assert.rejects(runCheckStandard(ROOT, { target: dir, timeoutMs: 50 }), (e) => e instanceof UserError && /did not finish/.test(e.message));
  } finally {
    fs.rmSync(dir, { recursive: true, force: true });
  }
});

test('runCheckStandard: a missing PowerShell is a plain message', async () => {
  await assert.rejects(
    runCheckStandard(ROOT, { target: ROOT, env: { PLAYBOOK_POWERSHELL: 'no-such-powershell-xyz' } }),
    (e) => e instanceof UserError && /not available/.test(e.message),
  );
});

test('summarizeCheck: counts ACCEPTED and lists accepted lines apart from FAIL lines', () => {
  const report = {
    result: 'FAIL',
    target: 'C:\\x',
    template: false,
    playbookVersion: 'v1',
    counts: { PASS: 1, WARN: 0, FAIL: 1, SKIP: 0, ACCEPTED: 2 },
    checks: [
      { id: 'a.pass', status: 'PASS', message: 'fine', file: '' },
      { id: 'sql.tests', status: 'FAIL', message: 'no test file', file: '' },
      { id: 'php.version', status: 'ACCEPTED', message: 'PHP 8.3', file: 'x.sh', originalStatus: 'FAIL', exception: '.ai/decisions/exception-php.md', kind: 'later', until: 'the move to Azure', reviewBy: '2027-01-01' },
      { id: 'secrets.pem', status: 'ACCEPTED', message: 'cert', file: '', originalStatus: 'WARN', exception: '.ai/decisions/exception-cert.md', kind: 'accepted', until: '', reviewBy: '2027-02-01' },
    ],
  };
  const s = summarizeCheck(report);
  assert.deepEqual(s.counts, { PASS: 1, WARN: 0, FAIL: 1, SKIP: 0, ACCEPTED: 2 });
  assert.equal(s.fails.length, 1);
  assert.deepEqual(s.accepted.map((x) => x.id), ['php.version', 'secrets.pem']);
  assert.match(s.text, /1 fail, 0 skip, 2 accepted\)/);
  const [failPart, accPart] = s.text.split('ACCEPTED lines');
  assert.match(failPart, /- sql\.tests: no test file/);
  assert.doesNotMatch(failPart, /php\.version/);
  assert.match(accPart, /- php\.version: PHP 8\.3 \[x\.sh\] \(was FAIL; later, until the move to Azure; \.ai\/decisions\/exception-php\.md, review by 2027-01-01\)/);
  assert.match(accPart, /- secrets\.pem: cert \(was WARN; accepted; /);
});

test('summarizeCheck: an older report without ACCEPTED still works', () => {
  const s = summarizeCheck({ result: 'PASS', counts: { PASS: 3, WARN: 0, FAIL: 0, SKIP: 1 }, checks: [] });
  assert.equal(s.counts.ACCEPTED, 0);
  assert.match(s.text, /No FAIL lines/);
  assert.doesNotMatch(s.text, /ACCEPTED lines/);
});

test('an organization playbook (org/org.json): its own standards, one owner, its shapes and profile defaults', async () => {
  const lib = await import('../lib/playbook.js');
  const root = fs.mkdtempSync(path.join(os.tmpdir(), 'org-playbook-'));
  process.env.PLAYBOOK_IGNORE_ORG = '0';
  try {
    fs.cpSync(path.join(ROOT, 'templates', 'org'), path.join(root, 'org'), { recursive: true });
    fs.mkdirSync(path.join(root, 'templates'));
    fs.copyFileSync(path.join(ROOT, 'templates', 'project-profile.md'), path.join(root, 'templates', 'project-profile.md'));
    const orgJson = path.join(root, 'org', 'org.json');
    const j = JSON.parse(fs.readFileSync(orgJson, 'utf8'));
    j.profileDefaultsProtected = { 'Sign-in provider now': 'The org portal' };
    j.notes = ['Every app is reviewed by the org security team.'];
    fs.writeFileSync(orgJson, JSON.stringify(j));

    const ctx = lib.orgContext(root);
    assert.deepEqual(ctx.owners, ['myorg']);
    assert.deepEqual(lib.listStandardFiles(root), ['README.md', 'org.md']);
    assert.equal(lib.readVersions(root).json.serverOs.myorg.id, 'ubuntu');

    const d = lib.getDecisionPath(root, { org: 'myorg', isProtected: true });
    assert.equal(d.organization.answer, 'My Org');
    assert.equal(d.shape.answer, 'Web');
    assert.equal(d.shape.needsException, false);
    assert.ok(d.notes.includes('Every app is reviewed by the org security team.'));
    assert.ok(d.chatToolFiles.includes('standards/org.md'));
    assert.ok(!d.chatToolFiles.includes('standards/identity.md'), 'files the organization does not have are not listed');
    assert.equal(lib.getDecisionPath(root, { org: 'myorg', shape: 'desktop' }).shape.needsException, true);
    assert.throws(() => lib.getDecisionPath(root, { org: 'orga' }), /Owner must be one of: myorg/);

    const t = lib.getProfileTemplate(root, { org: 'myorg', isProtected: true }).text;
    assert.match(t, /^\| Owning organization \| My Org \|/m);
    assert.match(t, /^\| Sign-in provider now \| The org portal \|/m);
    assert.match(t, /^\| Server OS \| Ubuntu 24\.04 \|/m);

    const f = lib.findRule(root, { query: 'server os' });
    assert.ok(f.matches.length > 0 && f.matches.every((m) => m.appliesTo.join() === 'My Org'));
  } finally {
    process.env.PLAYBOOK_IGNORE_ORG = '1';
    fs.rmSync(root, { recursive: true, force: true });
  }
});

test('with PLAYBOOK_IGNORE_ORG=1 the playbook serves the example organizations', async () => {
  const lib = await import('../lib/playbook.js');
  assert.deepEqual(lib.orgContext(ROOT).owners, ['orga', 'orgb', 'personal']);
});
