import { randomUUID } from 'node:crypto';
import { link, readFile, readdir, unlink, writeFile } from 'node:fs/promises';
import { homedir } from 'node:os';
import { join, resolve } from 'node:path';

const uuid = /^[0-9a-f]{8}-(?:[0-9a-f]{4}-){3}[0-9a-f]{12}$/i;

export function desktopRoots(env = process.env, platform = process.platform) {
  if (platform !== 'win32') return [];
  if (env.CLAUDE_CONFIG_DIR && resolve(env.CLAUDE_CONFIG_DIR).toLowerCase() !== join(homedir(), '.claude').toLowerCase()) return [];
  const roots = [];
  if (env.LOCALAPPDATA) {
    for (const name of ['Claude-3p', 'Claude-Data']) roots.push(join(env.LOCALAPPDATA, name, 'claude-code-sessions'));
    roots.push(join(env.LOCALAPPDATA, 'Packages', 'Claude_pzs8sxrjxfjjc', 'LocalCache', 'Roaming', 'Claude', 'claude-code-sessions'));
  }
  if (env.APPDATA) roots.push(join(env.APPDATA, 'Claude', 'claude-code-sessions'));
  return roots;
}

async function entries(dir) {
  try { return await readdir(dir, { withFileTypes: true }); }
  catch (error) { if (error.code === 'ENOENT') return []; throw error; }
}

async function profiles(roots) {
  const result = [];
  for (const root of roots) {
    for (const org of await entries(root)) {
      if (!org.isDirectory() || !uuid.test(org.name)) continue;
      const parent = join(root, org.name);
      for (const user of await entries(parent)) {
        if (user.isDirectory() && uuid.test(user.name)) result.push(join(parent, user.name));
      }
    }
  }
  return result;
}

// Code keeps a per-account sidebar index separate from the SDK transcript.
// A Desktop-created local ID need not equal the CLI session ID.
export async function readDesktopIndex(roots) {
  const dirs = await profiles(roots);
  if (dirs.length !== 1) return;
  const [dir] = dirs;
  const sessions = new Map(), deleted = new Set(), localIds = new Map();
  for (const file of await entries(dir)) {
    if (!file.isFile()) continue;
    if (file.name.startsWith('deleted_') && uuid.test(file.name.slice(8))) deleted.add(file.name.slice(8));
    if (!file.name.startsWith('local_') || !file.name.endsWith('.json')) continue;
    const text = await readFile(join(dir, file.name), 'utf8').catch(error => {
      if (error.code !== 'ENOENT') throw error;
    });
    if (text === undefined) continue;
    const row = JSON.parse(text);
    if (row.recordKind !== 'ccd' || row.sessionId + '.json' !== file.name) continue;
    if (row.cliSessionId && !row.isArchived) {
      sessions.set(row.cliSessionId, typeof row.title === 'string' ? row.title : '');
      if (uuid.test(row.sessionId.slice(6))) localIds.set(row.cliSessionId, row.sessionId.slice(6));
    }
  }
  // Desktop can delete its last reference while the SDK transcript remains.
  for (const [id, local] of localIds) {
    if (deleted.has(local) || deleted.has(id)) sessions.delete(id);
  }
  return { dir, sessions, deleted, localIds };
}

// Desktop keys deletion markers by the local ID, which can differ from the SDK ID.
export async function removeClaudeReference(roots, id) {
  const index = await readDesktopIndex(roots);
  const local = index?.localIds.get(id);
  if (!local) return;
  const path = join(index.dir, 'local_' + local + '.json');
  const row = JSON.parse(await readFile(path, 'utf8'));
  if (row.cliSessionId !== id || row.sessionId !== 'local_' + local) return;
  await writeFile(join(index.dir, 'deleted_' + local), String(Date.now()), { flag: 'wx' })
    .catch(error => { if (error.code !== 'EEXIST') throw error; });
  await unlink(path);
}

// Publish only a new reference to a persisted transcript. Desktop owns the
// record from then on, including its title, archive state and permissions.
export async function publishClaudeSession(roots, catalog, id, cwd) {
  if (!uuid.test(id)) return;
  const index = await readDesktopIndex(roots);
  if (!index || index.sessions.has(id) || index.deleted.has(id)) return;
  const session = await catalog.info(id, cwd);
  if (!session || session.id !== id || !session.cwd) return;
  const sessionId = 'local_' + id;
  const row = {
    recordKind: 'ccd', sessionId, cliSessionId: id,
    cwd: session.cwd, originCwd: session.cwd, folderPlace: { cwd: session.cwd, realPath: session.cwd },
    createdAt: session.createdAt, lastActivityAt: session.updatedAt, lastFocusedAt: session.updatedAt,
    lastTurnEdgeAt: session.updatedAt, gitAnchors: [], alwaysAllowedReasons: [], sessionPermissionUpdates: [],
    title: session.title.text.split(/\r?\n/, 1)[0].slice(0, 120), isArchived: false,
    indexedAt: Date.now(), adoptedFromOtherSurface: true, fromCliTranscript: true,
  };
  const temp = join(index.dir, '.' + randomUUID() + '.tmp');
  await writeFile(temp, JSON.stringify(row), { flag: 'wx', mode: 0o600 });
  try {
    await link(temp, join(index.dir, sessionId + '.json'));
  } catch (error) {
    if (error.code !== 'EEXIST') throw error;
  } finally { await unlink(temp); }
}
