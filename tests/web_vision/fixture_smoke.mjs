import assert from 'node:assert/strict';
import { createServer } from 'node:http';
import { readFile } from 'node:fs/promises';
import { resolve, extname, sep } from 'node:path';
import { chromium } from 'playwright';
import { prepareWebVision } from '../../scripts/prepare-web-vision.mjs';

await prepareWebVision();
const root = resolve('flutter_app/web');
const server = createServer(async (req, res) => {
  if (req.url === '/') { res.setHeader('Content-Type', 'text/html'); res.end('<script src="/processor_probe.js" defer></script><script type="module" src="/vision/vision_manager.js"></script>'); return; }
  if (req.url === '/processor_probe.js') {
    res.setHeader('Content-Type','text/javascript'); res.end(await readFile(resolve('.cache/web-vision-processor-probe.js'))); return;
  }
  const path = resolve(root, '.' + new URL(req.url, 'http://localhost').pathname);
  if (!path.startsWith(root + sep)) { res.writeHead(403).end(); return; }
  const type = { '.js':'text/javascript', '.mjs':'text/javascript', '.wasm':'application/wasm' }[extname(path)];
  try { res.setHeader('Content-Type', type || 'application/octet-stream'); res.end(await readFile(path)); }
  catch { res.writeHead(404).end(); }
});
await new Promise(resolve => server.listen(0, '127.0.0.1', resolve));
const port = server.address().port;

async function scenario(kind, fixture, mode = 'gpu', software = false) {
  const browser = await chromium.launch({ channel:'msedge', headless:true, args:[
    '--use-fake-device-for-media-stream', '--use-fake-ui-for-media-stream',
    `--use-file-for-fake-video-capture=${resolve('.cache/web-vision-fixtures', fixture + '.y4m')}`,
    `--use-angle=${software ? 'swiftshader' : 'd3d11'}`, '--force_high_performance_gpu',
  ] });
  const page = await browser.newPage();
  page.on('pageerror', e => console.error(e.message));
  try {
    await page.goto(`http://127.0.0.1:${port}`);
    await page.waitForFunction(() => !!window.gestureplayVision);
    await page.evaluate(() => {
      window.events = [];
      window.addEventListener('gestureplay-vision-fixture', e => {
        if (typeof e.detail === 'string') {
          const packet = JSON.parse(e.detail);
          window.events.push(packet);
          if (packet.type === 'landmarks' || packet.type === 'state') window.acceptVisionLandmarks(e.detail);
        }
      });
    });
    await page.evaluate(({kind,mode}) => window.gestureplayVision.command('fixture', kind, 'start', JSON.stringify({accelerator:mode})), {kind,mode});
    await page.waitForFunction(kind => window.events.filter(e => e.type === (kind === 'hand' ? 'landmarks' : 'pose')).length >= 35, kind, {timeout:60000});
    const frame = await page.evaluate(kind => window.events.filter(e => e.type === (kind === 'hand' ? 'landmarks' : 'pose')).at(-1), kind);
    if (kind === 'hand') {
      assert(frame.hands.length >= 1, 'fixture should produce at least one hand');
      assert.equal(frame.hands[0].landmarks.length, 21);
      const processed = await page.evaluate(() => JSON.parse(window.dartVisionPacket));
      assert.equal(processed.ready, true, 'real GPU landmarks should arm the existing Dart hand controller');
      assert(processed.hand_count >= 1);
      assert.equal(processed.accelerator, frame.accelerator);
      if (fixture === 'two_hands') {
        assert.equal(processed.hand_count, 2);
        assert.equal(processed.hands.left.ready, true);
        assert.equal(processed.hands.right.ready, true);
      }
    } else {
      assert.equal(frame.pose.length, 33);
      assert.equal(frame.hand_landmarks_available, true);
      assert(Object.hasOwn(frame, 'right_hand_wrist'));
      if (frame.right_hand_wrist !== null) {
        assert.equal(frame.right_hand_wrist.length, 3);
        assert(frame.right_hand_wrist.every(Number.isFinite));
      }
    }
    assert.equal(frame.accelerator, software || mode === 'cpu' ? 'cpu' : 'gpu');
    assert(frame.result_fps > 0 && frame.camera_fps > 0);
    assert(frame.pipeline_ms >= frame.processing_ms - 2);
    if (software) assert.match(frame.acceleration_note, /CPU/);
    else if (mode !== 'cpu') assert.match(frame.gpu_renderer, /NVIDIA|Intel|AMD/i);
    const summary = {kind, mode, accelerator:frame.accelerator, gpu:frame.gpu_renderer,
      fps:frame.result_fps, camera_fps:frame.camera_fps, processing_ms:frame.processing_ms,
      latency_ms:frame.pipeline_ms, latency_p95_ms:frame.latency_p95_ms, sharpness:frame.sharpness_score};
    await page.evaluate(() => window.gestureplayVision.command('fixture','hand','close','{}'));
    assert.equal(await page.locator('video').count(), 0);
    console.log('FIXTURE_PASS', JSON.stringify(summary));
  } catch (error) {
    console.error('LAST_EVENTS', await page.evaluate(() => window.events?.slice(-3)));
    throw error;
  } finally { await browser.close(); }
}
try {
  await scenario('hand', 'single_right');
  await scenario('hand', 'two_hands');
  await scenario('pose', 'pose');
  await scenario('hand', 'single_right', 'cpu');
  await scenario('hand', 'single_right', 'auto', true);
} finally { await new Promise(resolve => server.close(resolve)); }
