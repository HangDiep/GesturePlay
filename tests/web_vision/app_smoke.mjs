import assert from 'node:assert/strict';
import { createServer } from 'node:http';
import { readFile, mkdir } from 'node:fs/promises';
import { resolve, extname, sep } from 'node:path';
import { chromium } from 'playwright';

const root = resolve('flutter_app/build/web');
const server = createServer(async (req, res) => {
  let path = resolve(root, '.' + new URL(req.url, 'http://localhost').pathname);
  if (path === root) path = resolve(root, 'index.html');
  if (!path.startsWith(root + sep)) { res.writeHead(403).end(); return; }
  try {
    res.setHeader('Content-Type', {'.html':'text/html','.js':'text/javascript','.mjs':'text/javascript','.wasm':'application/wasm','.json':'application/json','.png':'image/png','.ttf':'font/ttf'}[extname(path)] || 'application/octet-stream');
    res.end(await readFile(path));
  } catch { res.writeHead(404).end(); }
});
await new Promise(resolve => server.listen(0,'127.0.0.1',resolve));
const browser = await chromium.launch({channel:'msedge',headless:true,args:[
  '--use-fake-device-for-media-stream','--use-fake-ui-for-media-stream','--use-angle=d3d11','--force_high_performance_gpu',
  `--use-file-for-fake-video-capture=${resolve('.cache/web-vision-fixtures/single_right.y4m')}`,
]});
const page = await browser.newPage({viewport:{width:1280,height:900}});
const errors = [];
page.on('pageerror', error => errors.push(error.message));
try {
  await page.addInitScript(() => {
    window.visionEvents = [];
    let manager;
    Object.defineProperty(window, 'gestureplayVision', {configurable:true,get:()=>manager,set:value=>{
      manager=value; const original=value.command; const watched=new Set();
      manager.command=async function(id,...args) {
        if (!watched.has(id)) {
          watched.add(id);
          window.addEventListener(`gestureplay-vision-${id}`,event=>{
            if (typeof event.detail==='string') {
              window.visionEvents.push(JSON.parse(event.detail));
              if (window.visionEvents.length>160) window.visionEvents.shift();
            }
          });
        }
        return original.call(this,id,...args);
      };
    }});
  });
  await page.goto(`http://127.0.0.1:${server.address().port}`);
  await page.waitForSelector('flt-semantics-placeholder',{timeout:60000,state:'attached'});
  await page.locator('flt-semantics-placeholder').evaluate(node=>node.click());
  await page.getByRole('button',{name:'TRẢI NGHIỆM GIAO DIỆN'}).click({timeout:30000});
  await page.getByLabel('Bàn tay / Webcam',{exact:true}).click({timeout:30000});
  await page.waitForFunction(()=>window.visionEvents.filter(e=>e.type==='landmarks').length>=25,null,{timeout:60000});
  await page.getByRole('button',{name:'Thông số FPS / GPU'}).click();
  await page.getByRole('button',{name:'Đóng',exact:true}).waitFor();
  const labels = await page.locator('body').innerText();
  assert.match(labels,/NVIDIA.*RTX 3050/);
  assert.match(labels,/Độ trễ ảnh/);
  assert.match(labels,/Độ nhạy/);
  await mkdir('.cache/web-vision-preview',{recursive:true});
  await page.screenshot({path:'.cache/web-vision-preview/performance.png'});
  await page.getByRole('button',{name:'Đóng',exact:true}).click();
  await page.getByRole('button',{name:'BẮT ĐẦU SINH TỒN',exact:true}).click();
  await page.waitForFunction(()=>window.visionEvents.filter(e=>e.type==='landmarks').length>=55,null,{timeout:30000});
  const latest = await page.evaluate(()=>window.visionEvents.filter(e=>e.type==='landmarks').at(-1));
  assert.equal(latest.accelerator,'gpu');
  await page.screenshot({path:'.cache/web-vision-preview/game.png'});
  assert.equal(errors.length,0,errors.join('\n'));
  console.log('APP_GPU_GAME_PASS',JSON.stringify({renderer:latest.gpu_renderer,fps:latest.result_fps,processing_ms:latest.processing_ms,latency_ms:latest.pipeline_ms}));
} catch(error) {
  console.error('APP_ERRORS',errors);
  console.error('APP_LABELS',await page.locator('[aria-label]').evaluateAll(nodes=>nodes.map(n=>n.getAttribute('aria-label')).slice(-65)));
  await mkdir('.cache/web-vision-preview',{recursive:true});
  await page.screenshot({path:'.cache/web-vision-preview/failure.png'});
  throw error;
} finally { await browser.close(); await new Promise(resolve=>server.close(resolve)); }
