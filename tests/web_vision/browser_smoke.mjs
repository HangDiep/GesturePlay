import assert from 'node:assert/strict';
import { createServer } from 'node:http';
import { readFile } from 'node:fs/promises';
import { resolve, extname, sep } from 'node:path';
import { chromium } from 'playwright';

const root = resolve('flutter_app/web');
const types = { '.js':'text/javascript', '.mjs':'text/javascript', '.cjs':'text/javascript', '.wasm':'application/wasm', '.task':'application/octet-stream' };
const server = createServer(async (req, res) => {
  if (req.url === '/') {
    res.setHeader('Content-Type', 'text/html');
    res.end('<!doctype html><script type="module" src="/vision/vision_manager.js"></script>'); return;
  }
  const path = resolve(root, '.' + new URL(req.url, 'http://localhost').pathname);
  if (!path.startsWith(root + sep)) { res.writeHead(403).end(); return; }
  try { res.setHeader('Content-Type', types[extname(path)] || 'application/octet-stream'); res.end(await readFile(path)); }
  catch { res.writeHead(404).end(); }
});
await new Promise(resolve => server.listen(0, '127.0.0.1', resolve));
const port = server.address().port;
let browser, page;
try {
  browser = await chromium.launch({ channel: 'msedge', headless: true, args: [
    '--use-fake-device-for-media-stream', '--use-fake-ui-for-media-stream',
    '--use-angle=d3d11', '--force_high_performance_gpu',
  ] });
  page = await browser.newPage();
  page.on('pageerror', error => console.error('PAGE:', error.message));
  page.on('console', message => { if (message.type() === 'error') console.error('BROWSER:', message.text()); });
  await page.goto(`http://127.0.0.1:${port}`);
  await page.waitForFunction(() => !!window.gestureplayVision);
  await page.evaluate(() => {
    window.testEvents = [];
    for (const id of ['hands', 'body']) window.addEventListener(`gestureplay-vision-${id}`, event => {
      if (typeof event.detail === 'string') window.testEvents.push({ id, ...JSON.parse(event.detail) });
    });
  });
  await page.evaluate(() => window.gestureplayVision.command('hands', 'hand', 'start', JSON.stringify({ accelerator:'gpu' })));
  await page.waitForFunction(() => window.testEvents.filter(e => e.type === 'landmarks').length >= 12, null, { timeout: 60000 });
  const hand = await page.evaluate(() => window.testEvents.filter(e => e.type === 'landmarks').at(-1));
  assert.equal(hand.accelerator, 'gpu');
  assert.doesNotMatch(hand.gpu_renderer, /swiftshader|software|llvmpipe/i);
  assert(hand.processing_ms >= 0 && hand.pipeline_ms >= 0);
  assert(hand.width > 0 && hand.height > 0);
  assert(hand.sharpness_score >= 0);
  console.log('HAND_GPU_PASS', JSON.stringify({ renderer:hand.gpu_renderer, processing_ms:hand.processing_ms, pipeline_ms:hand.pipeline_ms, size:[hand.width,hand.height] }));
  await page.evaluate(() => window.gestureplayVision.command('body', 'pose', 'start', JSON.stringify({ accelerator:'gpu' })));
  await page.waitForFunction(() => window.testEvents.filter(e => e.type === 'pose').length >= 8, null, { timeout: 60000 });
  const body = await page.evaluate(() => window.testEvents.filter(e => e.type === 'pose').at(-1));
  assert.equal(body.accelerator, 'gpu');
  const handStop = await page.evaluate(() => window.testEvents.some(e => e.id === 'hands' && e.camera_phase === 'stopped'));
  assert(handStop);
  console.log('POSE_GPU_PASS', JSON.stringify({ renderer:body.gpu_renderer, processing_ms:body.processing_ms, pipeline_ms:body.pipeline_ms }));
  await page.evaluate(() => window.gestureplayVision.command('body', 'pose', 'close', '{}'));
  assert.equal(await page.locator('video').count(), 0);
  console.log('CAMERA_RELEASE_PASS');
} catch (error) {
  console.error('LAST_EVENTS', await page?.evaluate(() => ({ events:window.testEvents?.slice(-4), videos:[...document.querySelectorAll('video')].map(v => ({width:v.videoWidth,height:v.videoHeight,time:v.currentTime,ready:v.readyState})) })));
  throw error;
} finally {
  await browser?.close(); await new Promise(resolve => server.close(resolve));
}
