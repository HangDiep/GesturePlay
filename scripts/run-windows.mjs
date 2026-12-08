import { root, findFlutter, startFlutter, waitForExit, stopChild } from './flutter-tools.mjs';
import { ensureAccountApi } from './account-api.mjs';

let child, accounts;
try {
  accounts = await ensureAccountApi();
  child = startFlutter(findFlutter(), ['run', '-d', 'windows', `--dart-define=GESTUREPLAY_ROOT=${root}`, ...process.argv.slice(2)]);
  for (const signal of ['SIGINT', 'SIGTERM']) process.once(signal, () => { stopChild(child); stopChild(accounts); process.exit(0); });
  process.exitCode = await waitForExit(child);
  stopChild(accounts);
} catch (error) {
  console.error(error.message);
  stopChild(child);
  stopChild(accounts);
  process.exitCode = 1;
}
