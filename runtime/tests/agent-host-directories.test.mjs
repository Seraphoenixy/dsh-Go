// Host folder browsing for external agents: GET/POST /agent-backends/directories.
// Runs the same checks against the standalone agent-host and the bridge copy.
import assert from 'node:assert/strict';
import { mkdirSync, mkdtempSync, readdirSync, rmSync, writeFileSync } from 'node:fs';
import { createServer } from 'node:http';
import { tmpdir } from 'node:os';
import { join } from 'node:path';
import { test } from 'node:test';
import { createAgentRoutes as hostRoutes } from '../agent-host/lib/agents/routes.js';

function send(res, status, body) {
  res.writeHead(status, { 'cache-control': 'no-store', 'content-type': 'application/json; charset=utf-8' });
  res.end(JSON.stringify(body));
}

function withServer(createAgentRoutes, fn) {
  return async () => {
    const root = mkdtempSync(join(tmpdir(), 'agent-directories-'));
    mkdirSync(join(root, 'zeta'));
    mkdirSync(join(root, 'Beta'));
    mkdirSync(join(root, '.hidden'));
    mkdirSync(join(root, 'nested', 'child'), { recursive: true });
    writeFileSync(join(root, 'readme.txt'), 'not a folder');
    const hub = {
      listSnapshot: async () => ({ backends: [] }),
      liveSessions: () => [],
    };
    const routes = createAgentRoutes({ send, getHub: () => hub });
    const server = createServer(async (req, res) => {
      const url = new URL(req.url, 'http://agents.invalid');
      if (!await routes.handle(req, res, url.pathname, url)) send(res, 404, { error: { code: 'not-found' } });
    });
    await new Promise(resolve => server.listen(0, '127.0.0.1', resolve));
    const base = `http://127.0.0.1:${server.address().port}/dsh-go/v1/agent-backends`;
    const list = path => fetch(`${base}/directories?${new URLSearchParams({ path })}`);
    const create = (parent, name) => fetch(`${base}/directories`, {
      method: 'POST',
      headers: { 'content-type': 'application/json' },
      body: JSON.stringify({ parent, name }),
    });
    try {
      await fn({ root, base, list, create });
      routes.dispose();
    } finally {
      server.close();
      rmSync(root, { recursive: true, force: true });
    }
  };
}

for (const [variant, createAgentRoutes] of [['agent-host', hostRoutes]]) {
  test(`directories: list, errors, create, and backend capability (${variant})`, withServer(createAgentRoutes, async ({ root, base, list, create }) => {
    const level = await (await list(root)).json();
    assert.equal(level.path, root);
    assert.equal(level.home.length > 0, true);
    assert.equal(level.truncated, false);
    assert.equal(level.canCreateDirectory, true);
    assert.equal(level.crumbs.at(-1).path, root);
    assert.equal(level.crumbs[0].name.length > 0, true);
    assert.deepEqual(level.entries.map(entry => entry.name), ['.hidden', 'Beta', 'nested', 'zeta']);
    const hidden = level.entries.find(entry => entry.name === '.hidden');
    assert.equal(hidden.hidden, true);
    assert.equal(hidden.path, join(root, '.hidden'));
    assert.equal(level.entries.some(entry => entry.name === 'readme.txt'), false);

    const nested = await (await list(join(root, 'nested'))).json();
    assert.deepEqual(nested.entries.map(entry => entry.name), ['child']);
    assert.equal(nested.crumbs.at(-1).name, 'nested');

    const relative = await list('relative/path');
    assert.equal(relative.status, 400);
    assert.equal((await relative.json()).error.code, 'directory-picker/unreadable');

    const missing = await list(join(root, 'missing'));
    assert.equal(missing.status, 400);
    assert.equal((await missing.json()).error.code, 'directory-picker/unreadable');

    const file = await list(join(root, 'readme.txt'));
    assert.equal(file.status, 400);
    assert.equal((await file.json()).error.code, 'directory-picker/unreadable');

    const made = await create(root, 'fresh');
    assert.equal(made.status, 200);
    assert.equal((await made.json()).path, join(root, 'fresh'));
    assert.equal(readdirSync(root).includes('fresh'), true);

    const duplicate = await create(root, 'fresh');
    assert.equal(duplicate.status, 409);
    assert.equal((await duplicate.json()).error.code, 'directory-picker/exists');

    const invalid = await create(root, '../escape');
    assert.equal(invalid.status, 400);
    assert.equal((await invalid.json()).error.code, 'bad-request');

    const rootInfo = await (await fetch(base)).json();
    assert.equal(rootInfo.directories, true);

    const method = await fetch(`${base}/directories`, { method: 'PUT' });
    assert.equal(method.status, 405);
  }));
}
