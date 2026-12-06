#!/usr/bin/env node
// ai-playbook MCP server (stdio). Read-only: answers "what's the rule for X" from standards/*.md, hands out the project
// profile template, runs check-standard and makes retrofit plans (without writing them). The standard files stay the source of truth; this server only reads them.
// No network calls. Errors go to the client as plain sentences, never stack traces.

import { McpServer, ResourceTemplate } from '@modelcontextprotocol/sdk/server/mcp.js';
import { StdioServerTransport } from '@modelcontextprotocol/sdk/server/stdio.js';
import fs from 'node:fs';
import path from 'node:path';
import { fileURLToPath } from 'node:url';
import { z } from 'zod';
import {
  OWNERS,
  SHAPES,
  USERS,
  UserError,
  findPlaybookRoot,
  findRule,
  formatFindRule,
  getDecisionPath,
  getProfileTemplate,
  getRetrofitPlan,
  orgContext,
  listStandardFiles,
  listStandards,
  readSection,
  readStandard,
  readVersions,
  runCheckStandard,
} from './lib/playbook.js';

const pkg = JSON.parse(fs.readFileSync(path.join(path.dirname(fileURLToPath(import.meta.url)), 'package.json'), 'utf8'));

const READ_ONLY = { readOnlyHint: true, destructiveHint: false, idempotentHint: true, openWorldHint: false };

function text(t) {
  return { content: [{ type: 'text', text: t }] };
}
function json(obj) {
  return text(JSON.stringify(obj, null, 2));
}

/** A plain sentence for the client. Unexpected errors are logged to stderr (the client's log) and not sent. */
function plainError(err) {
  if (err instanceof UserError) return err.message;
  process.stderr.write(`ai-playbook MCP: unexpected error: ${String(err?.message || err).split('\n')[0]}\n`);
  return 'The playbook server hit an unexpected problem and could not do that. Its log (stderr) has the detail.';
}

/** Wrap a tool so any failure becomes a plain-language error result. */
function safe(fn) {
  return async (args) => {
    try {
      const root = findPlaybookRoot();
      return await fn(root, args ?? {});
    } catch (err) {
      return { content: [{ type: 'text', text: plainError(err) }], isError: true };
    }
  };
}

// The owners this playbook serves: the example organizations and Personal, or the one organization of an organization
// playbook (org/org.json). Read once at start; a playbook that cannot be found falls back to the examples.
function ownerContext() {
  try {
    return orgContext(findPlaybookRoot());
  } catch {
    return null;
  }
}
function ownersFor() {
  return ownerContext()?.owners ?? OWNERS;
}
function ownersHelp() {
  const ctx = ownerContext();
  if (ctx?.single) return `Owner: ${ctx.single.id} (${ctx.single.name})`;
  return 'Owner: orga (Org A), orgb (Org B), or personal (no organization standard)';
}

const orgSchema = z.enum(ownersFor()).describe(ownersHelp());
const shapeSchema = z.enum(SHAPES).describe('App shape: desktop, web, or web-and-desktop');
const usersSchema = z.array(z.enum(USERS)).max(3).describe('Who uses it: any of staff, students, families');

export function createServer() {
  const server = new McpServer({ name: 'ai-playbook', version: pkg.version });

  server.registerTool(
    'list_standards',
    {
      title: 'List the standard files',
      description:
        'List the Org A and Org B standard files (standards/*.md) with a one-line summary each, plus the playbook version.',
      inputSchema: {},
      annotations: READ_ONLY,
    },
    safe(async (root) => json(listStandards(root))),
  );

  server.registerTool(
    'read_standard',
    {
      title: 'Read a standard file or one section',
      description:
        'Return one standard file by name (for example "org-b" or "server-baseline.md"), or only one section of it by heading (for example "PHP version rule"). Names must be files listed by list_standards.',
      inputSchema: {
        name: z.string().min(1).max(200).describe('Standard file name, as listed by list_standards'),
        section: z.string().max(200).optional().describe('Optional heading; returns that section and its subsections'),
      },
      annotations: READ_ONLY,
    },
    safe(async (root, { name, section }) => {
      if (section && section.trim()) {
        const s = readSection(root, name, section);
        return text(`Source: standards/${s.file}#${s.anchor}\n\n${s.text}`);
      }
      const { file, text: body } = readStandard(root, name);
      return text(`Source: standards/${file}\n\n${body}`);
    }),
  );

  server.registerTool(
    'find_rule',
    {
      title: "Find the rule for X",
      description:
        'Search the standard for a question or keywords (for example "PHP version", "restricted users") and return the matching sections with file and heading to cite. Optional filters: organization and shape. Keyword scoring only; the files stay the source of truth.',
      inputSchema: {
        query: z.string().min(1).max(500).describe('Question or keywords'),
        org: orgSchema.optional(),
        shape: shapeSchema.optional(),
        limit: z.number().int().min(1).max(20).optional().describe('How many sections to return (default 5)'),
      },
      annotations: READ_ONLY,
    },
    safe(async (root, args) => text(formatFindRule(findRule(root, args)))),
  );

  server.registerTool(
    'get_decision_path',
    {
      title: 'Decision-tree answers for a project',
      description:
        'Given the organization (and optionally shape, protected or public, and who uses it), return the answers from the decision tree in standards/README.md, the notes that follow from them, and the list of files a chat-only tool should be given.',
      inputSchema: {
        org: orgSchema,
        shape: shapeSchema.optional().describe('App shape; the organization default when left out'),
        protected: z.boolean().optional().describe('true if people sign in (protected), false if public'),
        users: usersSchema.optional(),
      },
      annotations: READ_ONLY,
    },
    safe(async (root, { org, shape, protected: isProtected, users }) =>
      json(getDecisionPath(root, { org, shape, isProtected, users })),
    ),
  );

  server.registerTool(
    'get_profile_template',
    {
      title: 'Project profile template',
      description:
        'Return templates/project-profile.md. Give the organization (and optionally shape, protected, users) to pre-fill the defaults from the standard; rows it cannot answer keep REPLACE.',
      inputSchema: {
        org: orgSchema.optional().describe('Pre-fill for this organization; leave out for the blank template'),
        shape: shapeSchema.optional(),
        protected: z.boolean().optional(),
        users: usersSchema.optional(),
      },
      annotations: READ_ONLY,
    },
    safe(async (root, { org, shape, protected: isProtected, users }) => {
      const r = getProfileTemplate(root, { org, shape, isProtected, users });
      if (!r.prefilled) return text(r.text);
      const head = [`Pre-filled from: ${r.defaultsFrom.join(', ')}.`, r.note];
      if (r.unknownRows.length) head.push(`Rows not pre-filled (template has new rows): ${r.unknownRows.join(', ')}.`);
      return text(`${head.join('\n')}\n\n${r.text}`);
    }),
  );

  server.registerTool(
    'get_versions',
    {
      title: 'Pinned versions',
      description:
        'Return standards/versions.json: pinned versions, the PHP version rule inputs, approved colours and default Tauri permissions, and when it was last reviewed.',
      inputSchema: {},
      annotations: READ_ONLY,
    },
    safe(async (root) => text(readVersions(root).text)),
  );

  server.registerTool(
    'run_check_standard',
    {
      title: 'Run check-standard on a project',
      description:
        'Run scripts/check-standard.ps1 -Target <folder> -Json [-Template] with PowerShell against a project folder (full path) and return a summary (PASS/WARN/FAIL/SKIP/ACCEPTED counts, the FAIL lines, and the ACCEPTED lines that an exception file in .ai/decisions/exception-*.md covers) plus the full JSON report. Read-only: the script never changes a file.',
      inputSchema: {
        target: z.string().min(1).max(1000).describe('Full path of the project folder (a leading ~ is the home folder), for example ~/github/my-project'),
        template: z.boolean().optional().describe('Template mode: profile placeholders are warnings (template repositories only)'),
        reference: z
          .array(z.string().min(1).max(260))
          .max(50)
          .optional()
          .describe('Reference folders, relative to the project (for example a database schema export): skipped by code checks, still scanned for secrets. Adds to .ai/reference-paths.txt; changes no file.'),
      },
      annotations: { ...READ_ONLY, idempotentHint: true },
    },
    safe(async (root, { target, template, reference }) => {
      const { report, summary } = await runCheckStandard(root, { target, template: Boolean(template), reference });
      return {
        content: [
          { type: 'text', text: summary.text },
          { type: 'text', text: JSON.stringify(report, null, 2) },
        ],
        isError: false,
      };
    }),
  );

  server.registerTool(
    'get_retrofit_plan',
    {
      title: 'Retrofit plan for an existing project',
      description:
        'Run scripts/retrofit-plan.ps1 -Target <folder> -Stdout [-Template] against an existing project folder (full path) and return the retrofit plan as Markdown: one row per check-standard FAIL, WARN and ACCEPTED line with priority, rule, suggested action and an empty Decision column (fix / accept / later: <event>). Steps: checklists/retrofit.md. Read-only: -Stdout writes no file; save the plan yourself as .ai/decisions/retrofit-plan.md if wanted.',
      inputSchema: {
        target: z.string().min(1).max(1000).describe('Full path of the project folder (a leading ~ is the home folder), for example ~/github/my-project'),
        template: z.boolean().optional().describe('Template mode: profile placeholders are warnings (template repositories only)'),
        reference: z
          .array(z.string().min(1).max(260))
          .max(50)
          .optional()
          .describe('Reference folders, relative to the project (for example a database schema export): skipped by code checks, still scanned for secrets. Adds to .ai/reference-paths.txt; changes no file.'),
      },
      annotations: { ...READ_ONLY, idempotentHint: true },
    },
    safe(async (root, { target, template, reference }) => {
      const { markdown } = await getRetrofitPlan(root, { target, template: Boolean(template), reference });
      return text(markdown);
    }),
  );

  // Each standard file as a resource: playbook://standards/<name>
  server.registerResource(
    'standard',
    new ResourceTemplate('playbook://standards/{name}', {
      list: async () => {
        try {
          const root = findPlaybookRoot();
          return {
            resources: listStandardFiles(root).map((f) => ({
              uri: `playbook://standards/${f}`,
              name: f,
              mimeType: 'text/markdown',
            })),
          };
        } catch {
          return { resources: [] };
        }
      },
    }),
    { title: 'Standard file', description: 'One file from standards/ in the playbook', mimeType: 'text/markdown' },
    async (uri, { name }) => {
      try {
        let n = String(Array.isArray(name) ? name[0] : name ?? '');
        if (n.length > 200) throw new UserError('That standard file name is too long.');
        try {
          n = decodeURIComponent(n);
        } catch {
          throw new UserError('That resource address is not a valid standard file name.');
        }
        const { text: body } = readStandard(findPlaybookRoot(), n);
        return { contents: [{ uri: uri.href, mimeType: 'text/markdown', text: body }] };
      } catch (err) {
        throw new Error(plainError(err));
      }
    },
  );

  return server;
}

const isMain = process.argv[1] && path.resolve(process.argv[1]) === fileURLToPath(import.meta.url);
if (isMain) {
  try {
    findPlaybookRoot();
  } catch (err) {
    process.stderr.write(`ai-playbook MCP: ${err.message}\n`);
    process.exit(1);
  }
  const server = createServer();
  await server.connect(new StdioServerTransport());
  process.stderr.write('ai-playbook MCP server running on stdio (read-only)\n');
}
