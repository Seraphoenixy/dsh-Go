// Host directory browsing for the external agents' working folder picker.
// Paths are on the machine running this host; listing only returns folders so
// the App can pick a session cwd without depending on DSH's directoryPicker.
import { mkdir, readdir, stat } from 'node:fs/promises';
import { homedir } from 'node:os';
import { isAbsolute, join, parse, resolve, sep } from 'node:path';
import { AgentError } from './hub.js';

export const MAX_DIRECTORY_ENTRIES = 1000;

const unreadable = message => new AgentError('directory-picker/unreadable', message);
const MAX_PATH = 4096;

function resolveDirectory(input) {
  if (input === undefined || input === null || input === '') return homedir();
  if (typeof input !== 'string' || input.length > MAX_PATH || input.includes('\0')) {
    throw unreadable('directory path is invalid');
  }
  if (!isAbsolute(input)) throw unreadable('directory path must be absolute');
  return resolve(input);
}

function crumbsOf(path) {
  const { root } = parse(path);
  const rest = path.slice(root.length).split(sep).filter(Boolean);
  const crumbs = [{ name: root, path: root }];
  let current = root;
  for (const name of rest) {
    current = join(current, name);
    crumbs.push({ name, path: current });
  }
  return crumbs;
}

async function requireDirectory(path) {
  let info;
  try {
    info = await stat(path);
  } catch {
    throw unreadable('directory is not readable');
  }
  if (!info.isDirectory()) throw unreadable('path is not a directory');
  return info;
}

/** One directory level, shaped like DSH's `directoryPicker/list`. */
export async function listHostDirectory(input) {
  const path = resolveDirectory(input);
  await requireDirectory(path);
  let dirents;
  try {
    dirents = await readdir(path, { withFileTypes: true });
  } catch {
    throw unreadable('directory is not readable');
  }
  const folders = [];
  for (const entry of dirents) {
    let directory = entry.isDirectory();
    if (!directory && entry.isSymbolicLink()) {
      try {
        directory = (await stat(join(path, entry.name))).isDirectory();
      } catch {
        directory = false;
      }
    }
    if (!directory) continue;
    folders.push({ name: entry.name, path: join(path, entry.name), hidden: entry.name.startsWith('.') });
  }
  folders.sort((a, b) => a.name.localeCompare(b.name, 'en', { numeric: true, sensitivity: 'base' }));
  const truncated = folders.length > MAX_DIRECTORY_ENTRIES;
  return {
    v: 1,
    path,
    home: homedir(),
    crumbs: crumbsOf(path),
    entries: truncated ? folders.slice(0, MAX_DIRECTORY_ENTRIES) : folders,
    truncated,
    canCreateDirectory: true,
  };
}

/** Creates one child directory under [parent] and returns its absolute path. */
export async function createHostDirectory(parentInput, rawName) {
  if (typeof parentInput !== 'string' || parentInput.length === 0) {
    throw new AgentError('bad-request', 'parent is required');
  }
  const parent = resolveDirectory(parentInput);
  const name = typeof rawName === 'string' ? rawName.trim() : '';
  if (
    !name ||
    name === '.' ||
    name === '..' ||
    name.length > 255 ||
    name.includes('/') ||
    name.includes('\\') ||
    name.includes('\0')
  ) {
    throw new AgentError('bad-request', 'folder name is invalid');
  }
  await requireDirectory(parent);
  const target = join(parent, name);
  try {
    await mkdir(target);
  } catch (error) {
    if (error?.code === 'EEXIST') throw new AgentError('directory-picker/exists', 'folder already exists');
    throw new AgentError('directory-picker/create-failed', String(error?.message ?? error));
  }
  return target;
}
