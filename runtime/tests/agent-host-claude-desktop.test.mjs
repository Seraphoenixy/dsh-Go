import assert from 'node:assert/strict';
import { randomUUID } from 'node:crypto';
import { mkdir, mkdtemp, readFile, readdir, rm, writeFile } from 'node:fs/promises';
import { tmpdir } from 'node:os';
import { join } from 'node:path';
import { test } from 'node:test';
import { desktopRoots, publishClaudeSession } from '../agent-host/lib/agents/claude-desktop.js';
import { AgentHub } from '../agent-host/lib/agents/hub.js';
import { createAgentCommands, runAgentCommand } from '../agent-host/lib/agents/commands.js';

async function fixture(t) {
  const root = await mkdtemp(join(tmpdir(), 'dsh-ccd-'));
  t.after(() => rm(root, { recursive: true, force: true }));
  const roots = desktopRoots({ LOCALAPPDATA: root }, 'win32');
  const profile = join(roots[0], randomUUID(), randomUUID());
  await mkdir(profile, { recursive: true });
  const id = randomUUID(), existing = randomUUID(), cwd = join(root, 'project');
  const row = { recordKind: 'ccd', sessionId: 'local_' + randomUUID(), cliSessionId: existing, cwd, title: 'Desktop' };
  const original = join(profile, row.sessionId + '.json');
  await writeFile(original, JSON.stringify(row));
  const info = async id => ({ id, cwd, title: { text: 'First line\nDetails' }, createdAt: 100, updatedAt: 200 });
  const catalog = { info, list: async () => [await info(existing), await info(id)] };
  const session = {
    ref: { sessionId: id }, cwd, status: 'idle', capabilities: {}, history: async () => [],
    subscribe(fn) { this.emit = fn; return () => {}; }, async dispose() {},
  };
  const hub = new AgentHub({ dataRoot: root, claudeDesktopRoots: roots, load: async () => ({
    claudeBackend: { id: 'claude', catalog, open: async () => session }, codexBackend: { id: 'codex' }, ACP_PRESETS: [],
  }) });
  t.after(() => hub.dispose());
  return { hub, session, roots, profile, catalog, id, existing, cwd, original, row, file: join(profile, 'local_' + id + '.json') };
}

test('Claude: native Desktop names join by CLI id, reads never register other transcripts', async t => {
  const f = await fixture(t);
  const rows = await f.hub.sessions('claude', { cwd: f.cwd });
  assert.deepEqual(rows.map(row => row.id), [f.existing]);
  assert.equal(rows.find(row => row.id === f.existing).title, 'Desktop');
  assert.equal((await readdir(f.profile)).length, 1);
  await publishClaudeSession(f.roots, f.catalog, f.existing, f.cwd);
  assert.equal((await readdir(f.profile)).length, 1);
  assert.deepEqual(JSON.parse(await readFile(f.original)), f.row);
});

test('Claude: only the first completed root turn publishes a reference, without permissions or a transcript copy', async t => {
  const f = await fixture(t);
  const key = await f.hub.start({ backendId: 'claude', target: { kind: 'create', cwd: f.cwd } });
  f.session.emit([{ type: 'turn.end', parentCallId: 'nested' }]);
  await assert.rejects(readFile(f.file), { code: 'ENOENT' });
  f.session.emit([{ type: 'turn.end', turn: 1 }]);
  await f.hub.close(key);
  const row = JSON.parse(await readFile(f.file));
  assert.equal(row.cliSessionId, f.id);
  assert.equal(row.sessionId, 'local_' + f.id);
  assert.equal(row.cwd, f.cwd);
  assert.equal(row.fromCliTranscript, true);
  assert.equal(row.title, 'First line');
  assert.equal(row.permissionMode, undefined);
  assert.equal(row.messages, undefined);
  await writeFile(f.file, JSON.stringify({ ...row, title: 'Renamed', isArchived: true }));
  await publishClaudeSession(f.roots, f.catalog, f.id, f.cwd);
  assert.deepEqual(JSON.parse(await readFile(f.file)), { ...row, title: 'Renamed', isArchived: true });
});

test('Claude: ambiguous accounts, deleted sessions and isolated SDK homes stay separate', async t => {
  const f = await fixture(t);
  assert.deepEqual(desktopRoots({ LOCALAPPDATA: f.cwd, CLAUDE_CONFIG_DIR: f.cwd }, 'win32'), []);
  assert.deepEqual(desktopRoots({ LOCALAPPDATA: f.cwd }, 'linux'), []);
  await writeFile(join(f.profile, 'deleted_' + f.id), '');
  await publishClaudeSession(f.roots, f.catalog, f.id, f.cwd);
  await mkdir(join(f.roots[1], randomUUID(), randomUUID()), { recursive: true });
  await publishClaudeSession(f.roots, f.catalog, randomUUID(), f.cwd);
  assert.equal((await readdir(f.profile)).length, 2);
});

test('Claude: replay and later turns cannot recreate a removed Desktop entry', async t => {
  const f = await fixture(t);
  await publishClaudeSession(f.roots, f.catalog, f.id, f.cwd);
  f.session.history = async () => [{ type: 'turn.end', turn: 1 }];
  const key = await f.hub.start({ backendId: 'claude', target: { kind: 'resume', sessionId: f.id, cwd: f.cwd } });
  await rm(f.file);
  assert.equal((await readdir(f.profile)).length, 1);
  f.session.emit([{ type: 'turn.end', turn: 2 }]);
  await f.hub.close(key);
  await assert.rejects(readFile(f.file), { code: 'ENOENT' });
  await assert.rejects(f.hub.start({ backendId: 'claude', target: { kind: 'resume', sessionId: f.id, cwd: f.cwd } }), { code: 'not-found' });
});

test('Claude: malformed Desktop index does not expose unlisted SDK sessions', async t => {
  const f = await fixture(t);
  await writeFile(f.original, '{');
  await assert.rejects(f.hub.sessions('claude', { cwd: f.cwd }), { code: 'catalog-unavailable' });
  const key = await f.hub.start({ backendId: 'claude', target: { kind: 'create', cwd: f.cwd } });
  f.session.emit([{ type: 'turn.end', turn: 1 }]);
  await f.hub.close(key);
  assert.equal((await readdir(f.profile)).length, 1);
  assert.equal(await readFile(f.original, 'utf8'), '{');
});

test('Claude: removal of the last Desktop entry hides the remaining SDK transcript', async t => {
  const f = await fixture(t);
  assert.equal((await f.hub.sessions('claude')).length, 1);
  await writeFile(f.original, JSON.stringify({ ...f.row, isArchived: true }));
  assert.deepEqual(await f.hub.sessions('claude'), []);
  await writeFile(f.original, JSON.stringify(f.row));
  await writeFile(join(f.profile, 'deleted_' + f.row.sessionId.slice(6)), String(Date.now()));
  assert.deepEqual(await f.hub.sessions('claude'), []);
  await rm(f.original);
  assert.deepEqual(await f.hub.sessions('claude', { cwd: f.cwd }), []);
});

test('Claude: removing a reference keeps the other session visible and does not expose SDK-only transcripts', async t => {
  const f = await fixture(t);
  await publishClaudeSession(f.roots, f.catalog, f.id, f.cwd);
  assert.equal((await f.hub.sessions('claude')).length, 2);
  await rm(f.original);
  assert.deepEqual((await f.hub.sessions('claude')).map(row => row.id), [f.id]);
});

test('Codex: permanent deletion uses the native writer, never the archive action', async t => {
  const root = await mkdtemp(join(tmpdir(), 'codex-delete-'));
  const id = randomUUID();
  let calls = 0;
  const catalog = {
    list: async () => [{ id, cwd: root }],
    delete: async () => assert.fail('unexpected archive'),
  };
  const hub = new AgentHub({ dataRoot: root, load: async () => ({
    claudeBackend: { id: 'claude' }, codexBackend: { id: 'codex', catalog }, ACP_PRESETS: [],
  }) });
  t.after(async () => { await hub.dispose(); await rm(root, { recursive: true, force: true }); });
  await assert.rejects(hub.deleteSession('codex', id, root), { code: 'unsupported' });
  catalog.deletePermanently = async () => { throw new Error('thread already has an active writer'); };
  await assert.rejects(hub.deleteSession('codex', id, root), { code: 'busy' });
  catalog.deletePermanently = async (threadId, cwd) => {
    assert.equal(threadId, id);
    assert.equal(cwd, root);
    calls++;
  };
  assert.equal((await hub.deleteSession('codex', id, root)).deleted, id);
  assert.equal(calls, 1);
});

test('Claude: deletion validates the original location and only removes the exact Desktop reference after SDK success', async t => {
  const f = await fixture(t);
  const commands = createAgentCommands(f.hub);
  const request = { op: 'delete-session', backend: 'claude', sessionId: f.existing, cwd: f.cwd };
  const call = fields => runAgentCommand(commands, { ...request, ...fields });
  let called = 0;
  f.catalog.delete = async () => { called++; throw new Error('denied'); };
  assert.equal((await call({ sessionId: '../invalid' })).error.code, 'bad-request');
  assert.equal((await call({ backend: 'acp:agy' })).error.code, 'unsupported');
  assert.equal((await call({ cwd: 'wrong' })).error.code, 'not-found');
  assert.equal((await call({ sessionId: f.id })).error.code, 'not-found');
  assert.equal(called, 0);
  assert.equal((await call()).error.code, 'delete-failed');
  assert.equal(called, 1);
  assert.deepEqual(JSON.parse(await readFile(f.original)), f.row);
  f.catalog.delete = async (id, cwd) => {
    assert.equal(id, f.existing);
    assert.equal(cwd, f.cwd);
  };
  assert.deepEqual(await call(), { ok: true, result: { deleted: f.existing, indexPending: false } });
  assert.deepEqual(await readdir(f.profile), ['deleted_' + f.row.sessionId.slice(6)]);
  assert.deepEqual(await f.hub.sessions('claude'), []);
});

test('Claude: an active turn blocks deletion without closing the session', async t => {
  const f = await fixture(t);
  f.catalog.delete = async () => assert.fail('busy session was deleted');
  f.session.ref.sessionId = f.existing;
  f.session.status = 'running';
  const key = await f.hub.start({ backendId: 'claude', target: { kind: 'resume', sessionId: f.existing, cwd: f.cwd } });
  await assert.rejects(f.hub.deleteSession('claude', f.existing, f.cwd), { code: 'busy' });
  assert.equal(f.hub.liveSessions()[0].key, key);
});
