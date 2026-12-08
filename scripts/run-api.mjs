import { existsSync } from 'node:fs';
import { join } from 'node:path';
import { spawn } from 'node:child_process';
import { root, stopChild } from './flutter-tools.mjs';

const python = join(root, '.venv-api', process.platform === 'win32' ? 'Scripts/python.exe' : 'bin/python');
if (!existsSync(python)) {
  console.error('Chưa có môi trường tài khoản. Làm theo docs/ACCOUNT_API.md để cài .venv-api.');
  process.exit(1);
}
const raw = process.argv.slice(2);
const command = raw.includes('init-db') ? 'init-db' : raw.includes('check') ? 'check' : 'serve';
const lan = raw.includes('--lan') || process.env.npm_config_lan === 'true';
if (raw.some(a => !['serve', 'init-db', 'check', '--lan'].includes(a))) {
  console.error('Cách chạy: npm run api [-- --lan], npm run api:init hoặc npm run api:check');
  process.exit(1);
}
const child = spawn(python, ['-m', 'backend', command, ...(lan ? ['--host', '0.0.0.0'] : [])], {
  cwd: root, stdio: 'inherit', windowsHide: true,
  env: { ...process.env, PYTHONIOENCODING: 'utf-8' },
});
child.once('error', e => { console.error(e.message); process.exitCode = 1; });
child.once('exit', code => { process.exitCode = code ?? 1; });
for (const sig of ['SIGINT', 'SIGTERM']) process.once(sig, () => { stopChild(child); process.exit(0); });
