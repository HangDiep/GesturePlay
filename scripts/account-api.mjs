import { existsSync } from 'node:fs';
import { join } from 'node:path';
import { spawn } from 'node:child_process';
import { root, stopChild } from './flutter-tools.mjs';

async function healthy() {
  try {
    const r = await fetch('http://127.0.0.1:8000/api/health', { signal: AbortSignal.timeout(900) });
    const data = await r.json();
    return r.ok && data.service === 'gestureplay' && data.schema === 2;
  } catch { return false; }
}

export async function ensureAccountApi() {
  if (await healthy()) { console.log('Đã kết nối dịch vụ tài khoản đang chạy.'); return null; }
  const python = join(root, '.venv-api', process.platform === 'win32' ? 'Scripts/python.exe' : 'bin/python');
  if (!existsSync(python)) {
    console.log('Chưa cài dịch vụ tài khoản; vẫn chơi trải nghiệm được. Xem docs/ACCOUNT_API.md.');
    return null;
  }
  const child = spawn(python, ['-m', 'backend', 'serve', '--host', '127.0.0.1', '--port', '8000'], {
    cwd: root, windowsHide: true, stdio: ['ignore', 'inherit', 'inherit'],
    env: { ...process.env, PYTHONIOENCODING: 'utf-8' },
  });
  let error;
  child.once('error', e => { error = e; });
  const deadline = Date.now() + 12000;
  while (!error && child.exitCode == null && Date.now() < deadline) {
    if (await healthy()) { console.log('Dịch vụ tài khoản: http://127.0.0.1:8000'); return child; }
    await new Promise(resolve => setTimeout(resolve, 350));
  }
  stopChild(child);
  console.log('Chưa mở được dịch vụ tài khoản. Kiểm tra PostgreSQL/.env và chạy npm run api:init; vẫn chơi trải nghiệm được.');
  return null;
}
