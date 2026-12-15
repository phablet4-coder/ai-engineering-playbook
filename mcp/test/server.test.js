// Starts the server over stdio with the SDK client and calls every tool. Run: npm test (from the mcp folder).
import { Client } from '@modelcontextprotocol/sdk/client/index.js';
import { StdioClientTransport, getDefaultEnvironment } from '@modelcontextprotocol/sdk/client/stdio.js';
import assert from 'node:assert/strict';
import { execFileSync } from 'node:child_process';
import fs from 'node:fs';
import os from 'node:os';
import path from 'node:path';
import { after, before, describe, test } from 'node:test';
import { fileURLToPath } from 'node:url';
import { powershellCommand } from '../lib/playbook.js';

// These tests use the example organizations, also in an organization playbook (org/org.json).
process.env.PLAYBOOK_IGNORE_ORG = '1';

const HERE = path.dirname(fileURLToPath(import.meta.url));
const SERVER = path.join(HERE, '..', 'server.js');
const TEMPLATE_REPO = process.env.PLAYBOOK_TEST_TEMPLATE_REPO || path.join(os.homedir(), 'github', 'orga-desktop-template');

function powershellAvailable() {
  const exe = powershellCommand();
  try {
    execFileSync(exe, ['-NoProfile', '-NonInteractive', '-Command', '$PSVersionTable.PSVersion.Major'], {
      stdio: 'ignore',
      timeout: 30000,
      windowsHide: true,
    });
    return true;
  } catch {
    return false;
  }
}

function gitAvailable() {
  try {
    execFileSync('git', ['--version'], { stdio: 'ignore', windowsHide: true });
    return true;
  } catch {
    return false;
  }
}

let client;
const textOf = (r) => r.content.map((c) => c.text).join('\n');
const call = (name, args = {}) => client.callTool({ name, arguments: args });

before(async () => {
  // The SDK's trimmed default environment, as many MCP clients use (no PLAYBOOK_ROOT, no PATHEXT): the server must
  // find the playbook relative to server.js and still run PowerShell and git.
  const env = { ...getDefaultEnvironment(), PLAYBOOK_IGNORE_ORG: '1' };
  client = new Client({ name: 'playbook-mcp-test', version: '0.0.0' });
  await client.connect(new StdioClientTransport({ command: process.execPath, args: [SERVER], env, stderr: 'ignore' }));
});

after(async () => {
  await client?.close();
});

describe('playbook MCP server', () => {
  test('lists all eight tools, all read-only', async () => {
    const { tools } = await client.listTools();
    const names = tools.map((t) => t.name).sort();
    assert.deepEqual(names, [
      'find_rule',
      'get_decision_path',
      'get_profile_template',
      'get_retrofit_plan',
      'get_versions',
      'list_standards',
      'read_standard',
      'run_check_standard',
    ]);
    for (const t of tools) assert.equal(t.annotations?.readOnlyHint, true, `${t.name} is read-only`);
  });

  test('list_standards: every standard file with a summary and the version', async () => {
    const r = await call('list_standards');
    assert.ok(!r.isError, textOf(r));
    const data = JSON.parse(textOf(r));
    const files = data.standards.map((s) => s.file);
    assert.equal(files[0], 'standards/README.md');
    for (const f of ['org-a.md', 'org-b.md', 'server-baseline.md', 'identity.md']) {
      assert.ok(files.includes(`standards/${f}`), f);
    }
    for (const s of data.standards) assert.ok(s.summary.length > 3, `summary for ${s.file}`);
    assert.ok(data.playbookVersion && data.playbookVersion !== '', 'version');
  });

  test('read_standard: whole file and one section', async () => {
    const whole = await call('read_standard', { name: 'org-b' });
    assert.ok(!whole.isError);
    assert.match(textOf(whole), /^Source: standards\/org-b\.md/);
    assert.match(textOf(whole), /## Org B-only rules/);

    const sec = await call('read_standard', { name: 'server-baseline.md', section: 'PHP version rule' });
    assert.ok(!sec.isError, textOf(sec));
    assert.match(textOf(sec), /server-baseline\.md#php-version-rule/);
    assert.match(textOf(sec), /PHP 8\.4 or later/);
    assert.doesNotMatch(textOf(sec), /## SQL Server/);
  });

  test('read_standard: refuses path traversal and unknown names in plain language', async () => {
    for (const name of ['../../secret', '..\\..\\secret', '../README.md', 'C:\\Windows\\win.ini', 'nope']) {
      const r = await call('read_standard', { name });
      assert.equal(r.isError, true, name);
      assert.match(textOf(r), /standard file/i, name);
      assert.doesNotMatch(textOf(r), /\n\s+at /, 'no stack trace');
    }
    const badSection = await call('read_standard', { name: 'identity', section: 'No such heading' });
    assert.equal(badSection.isError, true);
    assert.match(textOf(badSection), /has no section called/);
  });

  test('find_rule: "PHP version" finds the version rule', async () => {
    const r = await call('find_rule', { query: 'PHP version' });
    assert.ok(!r.isError, textOf(r));
    const t = textOf(r);
    const first = t.split('\n').find((l) => l.startsWith('## 1.'));
    assert.match(first, /standards\/server-baseline\.md#php-version-rule/);
  });

  test('find_rule: "restricted users" for Org B finds the Org B roles and no Org A-only section', async () => {
    const r = await call('find_rule', { query: 'restricted users', org: 'orgb' });
    assert.ok(!r.isError, textOf(r));
    const t = textOf(r);
    const cites = t.split('\n').filter((l) => /^## \d+\./.test(l));
    assert.match(cites[0], /identity.md#org-b|org-b\.md#defaults/);
    assert.match(t, /restricted_user/);
    assert.ok(!cites.some((c) => /org-a\.md|#org-a/.test(c)), cites.join('; '));
  });

  test('find_rule: empty or bad input is a plain error', async () => {
    const r = await call('find_rule', { query: 'the of a' });
    assert.equal(r.isError, true);
    assert.match(textOf(r), /keywords/);
  });

  test('get_decision_path: orga / desktop', async () => {
    const r = await call('get_decision_path', { org: 'orga', shape: 'desktop', protected: true, users: ['students'] });
    assert.ok(!r.isError, textOf(r));
    const d = JSON.parse(textOf(r));
    assert.equal(d.organization.answer, 'Org A');
    assert.equal(d.shape.answer, 'Desktop');
    assert.equal(d.shape.needsException, false);
    assert.match(JSON.stringify(d.signIn.answer), /Entra ID/);
    assert.ok(d.uiKit.length === 1 && /desktop/i.test(Object.values(d.uiKit[0])[0]));
    assert.ok(d.chatToolFiles.includes('standards/org-a.md'));
    assert.ok(d.chatToolFiles.includes('standards/shape-desktop.md'));
    assert.ok(!d.chatToolFiles.includes('standards/org-b.md'));
    assert.ok(d.notes.some((n) => /student-safety/.test(n)));
  });

  test('get_decision_path: orgb / web', async () => {
    const r = await call('get_decision_path', { org: 'orgb', shape: 'web' });
    assert.ok(!r.isError, textOf(r));
    const d = JSON.parse(textOf(r));
    assert.equal(d.organization.answer, 'Org B');
    assert.equal(d.shape.answer, 'Web');
    assert.equal(d.shape.needsException, false);
    assert.match(JSON.stringify(d.signIn.answer), /the Org B portal/i);
    assert.ok(d.uiKit.some((k) => /Tabler/.test(JSON.stringify(k))));
    assert.ok(d.chatToolFiles.includes('standards/org-b.md'));
    assert.ok(d.chatToolFiles.includes('standards/shape-web.md'));
    assert.ok(d.chatToolFiles.includes('standards/identity.md'));

    const ex = JSON.parse(textOf(await call('get_decision_path', { org: 'orgb', shape: 'desktop' })));
    assert.equal(ex.shape.needsException, true);
  });

  test('personal owner: general files only, and a profile with no organization defaults', async () => {
    const r = await call('get_decision_path', { org: 'personal', shape: 'web' });
    assert.ok(!r.isError, textOf(r));
    const d = JSON.parse(textOf(r));
    assert.equal(d.organization.answer, 'Personal');
    assert.ok(d.chatToolFiles.includes('core/RULES.md'));
    assert.ok(!d.chatToolFiles.some((f) => /org-[ab]\.md|identity\.md/.test(f)), d.chatToolFiles.join(', '));
    const t = await call('get_profile_template', { org: 'personal', shape: 'web', protected: false });
    assert.ok(!t.isError, textOf(t));
    const text = textOf(t);
    assert.match(text, /\| Owning organization \| Personal \|/);
    assert.doesNotMatch(text, /\| (Kanidm|Behind the portal)/);
  });

  test('get_profile_template: blank and pre-filled', async () => {
    const blank = await call('get_profile_template');
    assert.ok(!blank.isError);
    const tmpl = fs.readFileSync(path.join(HERE, '..', '..', 'templates', 'project-profile.md'), 'utf8').replace(/\r\n/g, '\n');
    assert.equal(textOf(blank), tmpl.replace(/^\uFEFF/, ''));

    const pre = await call('get_profile_template', { org: 'orgb', shape: 'web', protected: true });
    assert.ok(!pre.isError, textOf(pre));
    const t = textOf(pre);
    assert.match(t, /\| Owning organization \| Org B \|/);
    assert.match(t, /\| App shape \| Web \|/);
    assert.match(t, /\| Server OS \| Oracle Linux 9 \|/);
    assert.match(t, /\| Sign-in provider now \| Behind the portal \(Org B\) \|/);
    assert.match(t, /\| Project name \| REPLACE \|/);
    assert.doesNotMatch(t, /Rows not pre-filled/);
  });

  test('get_versions: returns versions.json', async () => {
    const r = await call('get_versions');
    assert.ok(!r.isError);
    const v = JSON.parse(textOf(r));
    assert.equal(v.schema, 1);
    assert.ok(v.php.minimum);
  });

  test('run_check_standard: rejects a missing folder and a relative path', async () => {
    const missing = await call('run_check_standard', { target: path.join(HERE, 'no-such-folder-xyz') });
    assert.equal(missing.isError, true);
    assert.match(textOf(missing), /does not exist/);
    const rel = await call('run_check_standard', { target: '..\\..' });
    assert.equal(rel.isError, true);
    assert.match(textOf(rel), /not a full path/);
  });

  const canRun = powershellAvailable() && fs.existsSync(TEMPLATE_REPO);
  test(
    'run_check_standard: template repo in template mode has 0 FAIL',
    { skip: canRun ? false : 'PowerShell or the template repository is not available', timeout: 240000 },
    async () => {
      const r = await call('run_check_standard', { target: TEMPLATE_REPO, template: true });
      assert.ok(!r.isError, textOf(r));
      assert.match(r.content[0].text, /^check-standard: /);
      const report = JSON.parse(r.content[1].text);
      assert.equal(report.tool, 'check-standard');
      assert.equal(report.template, true);
      assert.equal(report.counts.FAIL, 0, r.content[0].text);
      assert.match(r.content[0].text, /No FAIL lines/);
      if (gitAvailable()) assert.notEqual(report.playbookVersion, 'unknown', 'git ran inside check-standard');
    },
  );

  const isoDay = (offset) => new Date(Date.now() + offset * 86400000).toISOString().slice(0, 10);
  const APPROVED = isoDay(-10);
  const REVIEW = isoDay(300);
  const REVIEW_TOO_LATE = isoDay(390);

  // A copy of the check-standard test fixture (scripts/tests/fixtures) plus one case's exception files, in the temp folder.
  function fixtureWith(caseName) {
    const fixtures = path.join(HERE, '..', '..', 'scripts', 'tests', 'fixtures');
    const dir = fs.mkdtempSync(path.join(os.tmpdir(), 'playbook-mcp-fixture-'));
    fs.cpSync(path.join(fixtures, 'base'), dir, { recursive: true });
    if (caseName) {
      const dest = path.join(dir, '.ai', 'decisions');
      fs.cpSync(path.join(fixtures, 'exceptions', caseName), dest, { recursive: true });
      // Fill the fixtures' placeholder dates, as scripts/tests/run-tests.ps1 does (review dates stay within one year).
      for (const name of fs.readdirSync(dest).filter((n) => /^exception-.*\.md$/.test(n))) {
        const f = path.join(dest, name);
        const text = fs.readFileSync(f, 'utf8')
          .replaceAll('{{APPROVED}}', APPROVED)
          .replaceAll('{{REVIEW}}', REVIEW)
          .replaceAll('{{REVIEW_TOO_LATE}}', REVIEW_TOO_LATE);
        fs.writeFileSync(f, text);
      }
    }
    return dir;
  }

  const canRunPs = powershellAvailable();
  test(
    'run_check_standard: ACCEPTED lines are counted and listed apart from FAIL lines',
    { skip: canRunPs ? false : 'PowerShell is not available', timeout: 240000 },
    async () => {
      const dir = fixtureWith('valid');
      try {
        const r = await call('run_check_standard', { target: dir });
        assert.ok(!r.isError, textOf(r));
        const summary = r.content[0].text;
        assert.match(summary, /0 fail, \d+ skip, 3 accepted\)/);
        assert.match(summary, /No FAIL lines/);
        assert.match(summary, /ACCEPTED lines \(covered by an exception file/);
        assert.match(summary, /- php\.version: .*\(was FAIL; accepted; \.ai\/decisions\/exception-legacy-sql\.md, review by \d{4}-\d{2}-\d{2}\)/);
        assert.ok(summary.includes(`review by ${REVIEW})`));
        const report = JSON.parse(r.content[1].text);
        assert.equal(report.counts.ACCEPTED, 3);
        assert.equal(report.counts.FAIL, 0);
        assert.equal(report.exceptions[0].state, 'valid');
      } finally {
        fs.rmSync(dir, { recursive: true, force: true });
      }
    },
  );

  test('get_retrofit_plan: rejects a missing folder and a relative path', async () => {
    const missing = await call('get_retrofit_plan', { target: path.join(HERE, 'no-such-folder-xyz') });
    assert.equal(missing.isError, true);
    assert.match(textOf(missing), /does not exist/);
    const rel = await call('get_retrofit_plan', { target: 'relative\\path' });
    assert.equal(rel.isError, true);
    assert.match(textOf(rel), /not a full path/);
  });

  test(
    'get_retrofit_plan: returns the plan as Markdown and writes no file',
    { skip: canRunPs ? false : 'PowerShell is not available', timeout: 240000 },
    async () => {
      const dir = fixtureWith('later');
      try {
        const before = fs.readdirSync(path.join(dir, '.ai', 'decisions')).sort();
        const r = await call('get_retrofit_plan', { target: dir });
        assert.ok(!r.isError, textOf(r));
        const md = textOf(r);
        assert.match(md, /^# Retrofit plan: Exception Fixture\n/);
        assert.match(md, /\| # \| Priority \| Status \| Check \| What was found \| Rule \| Suggested action \| Decision \|/);
        assert.match(md, /\| ACCEPTED \| `php\.version` \|.*\| later: the move to Azure \(exception-php-at-move\.md\) \|/);
        assert.match(md, /\| FAIL \| `sql\.migrations` \|.*\| {2}\|\n/);
        assert.match(md, /## Next steps/);
        assert.deepEqual(fs.readdirSync(path.join(dir, '.ai', 'decisions')).sort(), before, 'no file written');
      } finally {
        fs.rmSync(dir, { recursive: true, force: true });
      }
    },
  );

  test('resources: each standard file as playbook://standards/<name>', async () => {
    const { resources } = await client.listResources();
    assert.ok(resources.some((x) => x.uri === 'playbook://standards/README.md'));
    const read = await client.readResource({ uri: 'playbook://standards/identity.md' });
    assert.match(read.contents[0].text, /# Identity and sign-in/);
    await assert.rejects(client.readResource({ uri: 'playbook://standards/..%2F..%2Fsecret' }), /standard file/);
    await assert.rejects(client.readResource({ uri: 'playbook://standards/%E0%A4%A' }), (e) => !/\n\s+at /.test(e.message));
  });
});
