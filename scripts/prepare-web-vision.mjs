import { copyFile, mkdir, readdir, readFile } from 'node:fs/promises';
import { fileURLToPath } from 'node:url';
import { join, dirname, resolve } from 'node:path';

export async function prepareWebVision() {
  const root = dirname(dirname(fileURLToPath(import.meta.url)));
  const pkg = join(root, 'node_modules/@mediapipe/tasks-vision');
  const destination = join(root, 'flutter_app/web/vision');
  const metadata = JSON.parse(await readFile(join(pkg, 'package.json'), 'utf8'));
  if (metadata.version !== '0.10.32') throw new Error('Chạy npm install để chuẩn bị đúng MediaPipe Web 0.10.32.');
  await mkdir(join(destination, 'vendor/wasm'), { recursive: true });
  await mkdir(join(destination, 'models'), { recursive: true });
  await copyFile(join(pkg, 'vision_bundle.mjs'), join(destination, 'vendor/vision_bundle.mjs'));
  await copyFile(join(pkg, 'vision_bundle.cjs'), join(destination, 'vendor/vision_bundle.js'));
  for (const name of await readdir(join(pkg, 'wasm'))) {
    if (/\.(wasm|js)$/.test(name)) await copyFile(join(pkg, 'wasm', name), join(destination, 'vendor/wasm', name));
  }
  for (const name of ['hand_landmarker.task', 'pose_landmarker_lite.task']) {
    await copyFile(join(root, 'models', name), join(destination, 'models', name));
  }
}
if (process.argv[1] && fileURLToPath(import.meta.url) === resolve(process.argv[1])) {
  await prepareWebVision();
  console.log('MediaPipe Web GPU: thư viện và mô hình cục bộ đã sẵn sàng.');
}
