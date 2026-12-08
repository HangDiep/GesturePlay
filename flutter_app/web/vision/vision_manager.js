import { percentile } from './image_quality.mjs';

const sessions = new Map();
let owner = null;
class VisionSession {
  constructor(id, kind) { this.id = id; this.kind = kind; this.generation = 0; this.preview = true; }
  emit(event) {
    window.dispatchEvent(new CustomEvent(`gestureplay-vision-${this.id}`, { detail: event.type === 'preview' ? event.bytes : JSON.stringify(event) }));
  }
  state(phase, message, code = '') {
    this.emit({ type: 'state', epoch: this.epoch || 'web-idle', phase,
      camera_phase: phase, tracker_phase: phase, message, error_code: code,
      source: 'browser', ...this.info });
  }
  async stop(message = 'Đã đóng camera trình duyệt.') {
    ++this.generation;
    this.readyReject?.(new DOMException('Đã dừng', 'AbortError')); this.readyReject = null;
    if (this.video && this.callback != null) {
      this.video.cancelVideoFrameCallback?.(this.callback); cancelAnimationFrame(this.callback);
    }
    this.callback = null;
    this.worker?.terminate(); this.worker = null;
    this.stream?.getTracks().forEach(track => track.stop()); this.stream = null;
    if (this.video) { this.video.pause(); this.video.srcObject = null; this.video.remove(); this.video = null; }
    this.busy = false;
    if (owner === this) owner = null;
    this.state('stopped', message);
  }
  async start(options) {
    await this.stop();
    if (owner && owner !== this) await owner.stop('Camera chuyển sang chế độ nhận diện khác.');
    owner = this;
    const generation = ++this.generation;
    this.epoch = crypto.randomUUID(); this.sequence = 0;
    this.info = {}; this.preview = true; this.busy = false;
    this.frameCount = 0; this.resultCount = 0; this.cameraFps = 0; this.resultFps = 0;
    this.windowAt = performance.now(); this.processing = []; this.latencies = [];
    this.state('starting', 'Đang mở camera và nạp nhận diện GPU…');
    try {
      if (!window.isSecureContext || !navigator.mediaDevices?.getUserMedia) throw new Error('Camera cần localhost hoặc HTTPS.');
      let stream = await navigator.mediaDevices.getUserMedia({ video: { width: { ideal: 640 }, height: { ideal: 480 }, frameRate: { ideal: 30, max: 30 } }, audio: false });
      if (generation !== this.generation) { stream.getTracks().forEach(track => track.stop()); return; }
      this.stream = stream;
      const index = Number(options.camera_index ?? 0);
      if (!Number.isInteger(index) || index < 0 || index > 20) throw new Error('Chỉ số camera không hợp lệ.');
      if (index > 0) {
        const cameras = (await navigator.mediaDevices.enumerateDevices()).filter(device => device.kind === 'videoinput');
        if (!cameras[index]) throw new Error(`Không tìm thấy camera số ${index}.`);
        stream.getTracks().forEach(track => track.stop());
        stream = await navigator.mediaDevices.getUserMedia({ video: { deviceId: { exact: cameras[index].deviceId }, width: { ideal: 640 }, height: { ideal: 480 }, frameRate: { ideal: 30, max: 30 } }, audio: false });
        if (generation !== this.generation) { stream.getTracks().forEach(track => track.stop()); return; }
        this.stream = stream;
      }
      const settings = stream.getVideoTracks()[0].getSettings();
      this.cameraSettings = { camera_width: settings.width, camera_height: settings.height, camera_nominal_fps: settings.frameRate };
      this.video = document.createElement('video');
      this.video.muted = true; this.video.playsInline = true;
      Object.assign(this.video.style, { position: 'fixed', width: '1px', height: '1px', opacity: '0', pointerEvents: 'none', left: '0', top: '0' });
      this.video.srcObject = stream; document.body.append(this.video);
      await this.video.play();
      if (generation !== this.generation) return;
      this.worker = new Worker(new URL('./vision_worker.js?revision=right-wrist-1', import.meta.url));
      const ready = new Promise((resolve, reject) => {
        this.readyReject = reject;
        this.worker.onmessage = ({ data }) => {
          if (generation !== this.generation) return;
          if (data.type === 'ready') { const { type, ...info } = data; this.info = info; this.readyReject = null; resolve(); }
          else if (data.type === 'error') { reject(new Error(data.message)); this.failed(data.message, generation); }
          else if (data.type === 'frame_done') this.busy = false;
          else if (data.type === 'preview') { if (this.preview) this.emit(data); }
          else this.result(data);
        };
        this.worker.onerror = error => {
          reject(new Error(error.message || 'Không nạp được thư viện nhận diện.'));
          this.failed(error.message || 'Nhận diện GPU bị gián đoạn.', generation);
        };
      });
      this.worker.postMessage({ type: 'init', kind: this.kind, accelerator: options.accelerator || 'auto' });
      let timeout;
      try { await Promise.race([ready, new Promise((_, reject) => { timeout = setTimeout(() => reject(new Error('Nạp mô hình quá lâu. Hãy kết nối lại.')), 45000); })]); }
      finally { clearTimeout(timeout); }
      if (generation !== this.generation) return;
      this.state('running', `Nhận diện bằng ${this.info.accelerator.toUpperCase()} đã sẵn sàng.`);
      this.schedule(generation);
    } catch (error) {
      if (generation !== this.generation) return;
      await this.stop();
      const message = error.name === 'NotAllowedError' ? 'Chưa được phép mở camera. Cho phép camera rồi kết nối lại.' : error.message;
      this.state('error', message, error.name || 'web_vision');
      throw error;
    }
  }
  failed(message, generation) {
    if (generation !== this.generation) return;
    // Stop tracks and invalidate late results, rather than freezing the last hand.
    this.stop().then(() => this.state('error', message, 'web_inference'));
  }
  schedule(generation) {
    const callback = async (now, metadata = {}) => {
      if (generation !== this.generation || !this.video) return;
      const isNew = this.video.currentTime !== this.lastVideoTime;
      this.lastVideoTime = this.video.currentTime;
      if (isNew) this.frameCount++;
      const elapsed = now - this.windowAt;
      if (elapsed >= 1000) {
        this.cameraFps = this.frameCount * 1000 / elapsed;
        this.resultFps = this.resultCount * 1000 / elapsed;
        this.frameCount = this.resultCount = 0; this.windowAt = now;
      }
      if (isNew && !this.busy && this.worker && this.video.readyState >= 2) {
        this.busy = true;
        const captured_at_ms = Date.now();
        try {
          const bitmap = await createImageBitmap(this.video);
          if (generation !== this.generation || !this.worker) { bitmap.close(); return; }
          this.worker.postMessage({ type: 'frame', bitmap, captured_at_ms, timestamp_ms: performance.now(), preview: this.preview }, [bitmap]);
        } catch (error) { this.failed(error.message, generation); }
      }
      if (generation !== this.generation || !this.video) return;
      this.callback = this.video.requestVideoFrameCallback ? this.video.requestVideoFrameCallback(callback) : requestAnimationFrame(callback);
    };
    this.callback = this.video.requestVideoFrameCallback ? this.video.requestVideoFrameCallback(callback) : requestAnimationFrame(callback);
  }
  result(data) {
    this.resultCount++;
    const pipeline_ms = Math.max(0, Date.now() - data.captured_at_ms);
    this.processing.push(data.processing_ms); this.latencies.push(pipeline_ms);
    if (this.processing.length > 90) { this.processing.shift(); this.latencies.shift(); }
    this.emit({ ...this.info, ...this.cameraSettings, ...data, epoch: this.epoch, seq: ++this.sequence,
      source: 'browser', camera_phase: 'running', tracker_phase: 'running',
      camera_fps: this.cameraFps, result_fps: this.resultFps, pipeline_ms,
      processing_p95_ms: percentile(this.processing, .95), latency_p95_ms: percentile(this.latencies, .95) });
  }
}

window.gestureplayVision = {
  async command(id, kind, action, json) {
    let session = sessions.get(id);
    if (!session) { session = new VisionSession(id, kind); sessions.set(id, session); }
    const values = JSON.parse(json || '{}');
    if (action === 'start' || action === 'restart') await session.start(values);
    else if (action === 'stop' || action === 'shutdown') await session.stop();
    else if (action === 'preview') session.preview = values.enabled === true;
    else if (action === 'close') { await session.stop(); sessions.delete(id); }
    else if (action !== 'connect') throw new Error('Lệnh camera không được hỗ trợ.');
  },
};
document.addEventListener('visibilitychange', () => {
  if (document.hidden && owner) owner.stop('Camera đã dừng vì trang ở nền. Kết nối lại khi quay về.');
});
window.addEventListener('pagehide', () => { for (const session of sessions.values()) session.stop(); });
