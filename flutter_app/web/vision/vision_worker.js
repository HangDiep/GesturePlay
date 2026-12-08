// The pinned MediaPipe WASM loader uses importScripts. A classic worker keeps
// inference off the Flutter thread without pretending module workers support it.
globalThis.exports = {};
importScripts('./vendor/vision_bundle.js');
const { FilesetResolver, HandLandmarker, PoseLandmarker } = globalThis.exports;
let imageQuality;

let poseHands;
let detector, kind, accelerator, renderer, note = '', canvas, context;
let lastQualityAt = -1000, lastPreviewAt = -1000, quality = {};
let previewBusy = false;
const sample = new OffscreenCanvas(96, 72);
const sampleContext = sample.getContext('2d', { willReadFrequently: true });

async function initialise(options) {
  ({ imageQuality } = await import('./image_quality.mjs'));
  kind = options.kind;
  const files = await FilesetResolver.forVisionTasks(new URL('./vendor/wasm', self.location.href).href);
  const create = async delegate => {
    const glCanvas = new OffscreenCanvas(640, 480);
    if (delegate === 'GPU') {
      const gl = glCanvas.getContext('webgl2', { powerPreference: 'high-performance', failIfMajorPerformanceCaveat: true });
      if (!gl) throw new Error('WebGL2 không khả dụng');
      const debug = gl.getExtension('WEBGL_debug_renderer_info');
      renderer = String(debug ? gl.getParameter(debug.UNMASKED_RENDERER_WEBGL) : gl.getParameter(gl.RENDERER));
      if (/swiftshader|llvmpipe|software|microsoft basic/i.test(renderer)) {
        gl.getExtension('WEBGL_lose_context')?.loseContext();
        throw new Error('Trình duyệt đang dùng đồ họa phần mềm');
      }
    }
    const baseOptions = { modelAssetPath: new URL(`./models/${kind === 'pose' ? 'pose_landmarker_lite.task' : 'hand_landmarker.task'}`, self.location.href).href, delegate };
    const common = { baseOptions, runningMode: 'VIDEO', canvas: glCanvas };
    if (kind === 'pose') {
      const poseDetector = await PoseLandmarker.createFromOptions(files, { ...common, numPoses: 1, outputSegmentationMasks: false });
      try {
        poseHands = await HandLandmarker.createFromOptions(files, {
          baseOptions: { modelAssetPath: new URL('./models/hand_landmarker.task', self.location.href).href, delegate },
          runningMode: 'VIDEO', numHands: 2, canvas: new OffscreenCanvas(640, 480),
        });
      } catch (error) { poseDetector.close(); throw error; }
      return poseDetector;
    }
    return HandLandmarker.createFromOptions(files, { ...common, numHands: 2 });
  };
  if (options.accelerator === 'cpu') {
    detector = await create('CPU'); accelerator = 'cpu'; renderer = 'CPU · WebAssembly';
  } else {
    try { detector = await create('GPU'); accelerator = 'gpu'; }
    catch (error) {
      if (options.accelerator === 'gpu') throw new Error(`Chưa khởi tạo được GPU: ${error.message}. Bật tăng tốc phần cứng hoặc chọn Tự động/CPU.`);
      detector = await create('CPU'); accelerator = 'cpu';
      note = `GPU không sẵn sàng; đang dùng CPU dự phòng. ${error.message}`;
      renderer = 'CPU · WebAssembly';
    }
  }
  postMessage({ type: 'ready', accelerator, gpu_renderer: renderer, acceleration_note: note, delegate: accelerator.toUpperCase(), model_revision: 'mediapipe-web-0.10.32/right-wrist-1' });
}

async function detect(message) {
  const { bitmap, captured_at_ms, timestamp_ms, preview } = message;
  try {
    const width = bitmap.width, height = bitmap.height;
    if (!canvas || canvas.width !== width || canvas.height !== height) {
      canvas = new OffscreenCanvas(width, height);
      context = canvas.getContext('2d');
    }
    // Mirror once. Reuse the same geometry/handedness correction as Android.
    context.setTransform(-1, 0, 0, 1, width, 0);
    context.drawImage(bitmap, 0, 0, width, height);
    context.resetTransform();
    const start = performance.now();
    const result = detector.detectForVideo(canvas, timestamp_ms);
    const handResult = kind === 'pose' ? poseHands.detectForVideo(canvas, timestamp_ms) : null;
    let left_pinch_ratio = null, right_hand_wrist = null;
    if (handResult) {
      const candidates = handResult.landmarks.map((marks, i) => ({ marks, label: handResult.handednesses?.[i]?.[0] }));
      // Same mirrored handedness correction as NativeHandProcessor: raw right is user's left.
      const right = candidates.filter(h => h.label?.categoryName?.toLowerCase() === 'left' && h.label.score >= .7);
      if (right.length === 1) {
        const wrist = right[0].marks[0];
        right_hand_wrist = [wrist.x, wrist.y, right[0].label.score];
      }
      const left = candidates.filter(h => h.label?.categoryName?.toLowerCase() === 'right' && h.label.score >= .7);
      if (left.length === 1) {
        const marks = left[0].marks;
        const distance = (a, b) => Math.hypot((marks[a].x - marks[b].x) * width, (marks[a].y - marks[b].y) * height);
        const palm = distance(5, 17);
        if (palm > 8) left_pinch_ratio = distance(4, 8) / palm;
      }
    }
    const processing_ms = performance.now() - start;
    const hands = kind === 'hand' ? result.landmarks.map((marks, i) => ({
      side: (result.handednesses ?? result.handedness)?.[i]?.[0]?.categoryName?.toLowerCase() ?? '',
      score: (result.handednesses ?? result.handedness)?.[i]?.[0]?.score ?? 0,
      landmarks: marks.map(p => [p.x, p.y]),
    })) : undefined;
    const pose = kind === 'pose' ? (result.landmarks[0] ?? []).map(p => [p.x, p.y, p.visibility ?? 0]) : undefined;
    if (timestamp_ms - lastQualityAt >= 500) {
      const marks = kind === 'pose' ? result.landmarks[0] : result.landmarks.flat();
      let left = 0, top = 0, right = 1, bottom = 1;
      if (marks?.length) {
        left = Math.max(0, Math.min(...marks.map(p => p.x)) - .05);
        right = Math.min(1, Math.max(...marks.map(p => p.x)) + .05);
        top = Math.max(0, Math.min(...marks.map(p => p.y)) - .05);
        bottom = Math.min(1, Math.max(...marks.map(p => p.y)) + .05);
      }
      if (right > left && bottom > top) {
        sampleContext.drawImage(canvas, left * width, top * height, (right - left) * width, (bottom - top) * height, 0, 0, 96, 72);
        quality = { ...imageQuality(sampleContext.getImageData(0, 0, 96, 72)), sharpness_region: marks?.length ? (kind === 'pose' ? 'cơ thể' : 'bàn tay') : 'toàn ảnh' };
      }
      lastQualityAt = timestamp_ms;
    }
    postMessage({ type: kind === 'pose' ? 'pose' : 'landmarks', captured_at_ms, timestamp_ms,
      width, height, hands, pose, left_pinch_ratio, right_hand_wrist, hand_landmarks_available: kind === 'pose', processing_ms, ...quality });
    // Preview is independent of recognition and is capped at 4 FPS / 320px.
    if (preview && !previewBusy && timestamp_ms - lastPreviewAt >= 250) {
      lastPreviewAt = timestamp_ms;
      previewBusy = true;
      const scale = Math.min(1, 320 / Math.max(width, height));
      const small = new OffscreenCanvas(Math.round(width * scale), Math.round(height * scale));
      small.getContext('2d').drawImage(canvas, 0, 0, small.width, small.height);
      small.convertToBlob({ type: 'image/jpeg', quality: .65 })
        .then(blob => blob.arrayBuffer())
        .then(bytes => postMessage({ type: 'preview', bytes: new Uint8Array(bytes) }, [bytes]))
        .catch(() => {}) // A failed preview must not interrupt recognition.
        .finally(() => { previewBusy = false; });
    }
    postMessage({ type: 'frame_done' });
  } finally { bitmap.close(); }
}
self.onmessage = async ({ data }) => {
  try {
    if (data.type === 'init') await initialise(data);
    else if (data.type === 'frame') await detect(data);
  } catch (error) {
    postMessage({ type: 'error', message: error.message || String(error) });
  }
};
