import argparse
import asyncio
from dataclasses import replace
import json
import logging
from pathlib import Path
import threading
import time

from config import AppConfig, configure_console
from core.shared_state import SharedState


class PoseRuntime:
    def __init__(self, index=0):
        self.index = index
        self.stop_event = threading.Event()
        self.thread = None
        self.latest = {"phase": "starting", "message": "Đang nạp nhận diện cơ thể…"}
        self.preview = None
        self.want_preview = True
        self.clean = True

    def start(self):
        self.thread = threading.Thread(target=self.run, name="pose-runtime", daemon=True)
        self.thread.start()

    def stop(self):
        self.stop_event.set()
        if self.thread:
            self.thread.join(12)
            self.clean = not self.thread.is_alive() and self.clean
        return self.clean

    def run(self):
        camera = None
        try:
            import cv2
            import mediapipe as mp
            from mediapipe.tasks import python
            from mediapipe.tasks.python import vision
            from core.camera import CameraWorker
            path = Path(__file__).resolve().parents[1] / "models/pose_landmarker_lite.task"
            if not path.is_file():
                raise RuntimeError("Chưa có pose_landmarker_lite.task. Chạy python tools/download_pose_model.py.")
            state = SharedState()
            camera = CameraWorker(replace(AppConfig(), camera_index=self.index), state)
            camera.start()
            options = vision.PoseLandmarkerOptions(
                base_options=python.BaseOptions(model_asset_path=str(path)),
                running_mode=vision.RunningMode.VIDEO, num_poses=1,
                min_pose_detection_confidence=.5, min_pose_presence_confidence=.5,
                min_tracking_confidence=.5, output_segmentation_masks=False)
            with vision.PoseLandmarker.create_from_options(options) as model:
                last_id, last_timestamp, preview_at = -1, -1, 0.0
                while not self.stop_event.is_set():
                    snapshot = state.snapshot()
                    if snapshot.camera.phase == "error":
                        raise RuntimeError(snapshot.camera.message)
                    frame = state.latest_frame()
                    if frame is None or frame.frame_id == last_id:
                        self.stop_event.wait(.01)
                        continue
                    last_id = frame.frame_id
                    age = (time.monotonic_ns() - frame.captured_at_ns) / 1e6
                    if age > 250:
                        continue
                    timestamp = max(last_timestamp + 1, frame.captured_at_ns // 1_000_000)
                    last_timestamp = timestamp
                    rgb = cv2.cvtColor(frame.bgr, cv2.COLOR_BGR2RGB)
                    result = model.detect_for_video(mp.Image(image_format=mp.ImageFormat.SRGB, data=rgb), timestamp)
                    # Include inference age in capture time. Dart rejects old
                    # results and independently watches for a stalled stream.
                    elapsed = (time.monotonic_ns() - frame.captured_at_ns) / 1e6
                    self.latest = {"type": "pose", "seq": frame.frame_id,
                        "captured_at_ms": int(time.time() * 1000 - elapsed),
                        "width": rgb.shape[1], "height": rgb.shape[0],
                        "pose": [[p.x, p.y, p.visibility or 0.] for p in result.pose_landmarks[0]] if result.pose_landmarks else []}
                    if self.want_preview and time.monotonic() - preview_at > .3:
                        h, w = frame.bgr.shape[:2]
                        small = cv2.resize(frame.bgr, (320, max(1, round(h * 320 / w))))
                        ok, encoded = cv2.imencode('.jpg', small, [cv2.IMWRITE_JPEG_QUALITY, 60])
                        if ok:
                            self.preview = encoded.tobytes()
                        preview_at = time.monotonic()
                    self.stop_event.wait(.06)
        except Exception as error:
            self.latest = {"phase": "error", "message": str(error)}
            logging.error("Pose recognition stopped: %s", type(error).__name__)
        finally:
            if camera:
                self.clean = camera.stop()


class PoseServer:
    def __init__(self):
        self.owner = None
        self.runtime = None

    async def handler(self, websocket):
        if self.owner is not None:
            await websocket.close(1013, 'Camera already controlled')
            return
        self.owner = websocket
        sender = asyncio.create_task(self.send(websocket))
        try:
            async for raw in websocket:
                try:
                    data = json.loads(raw)
                    if not isinstance(data, dict):
                        raise ValueError('Command required')
                    action = data.get('action')
                    if action == 'start':
                        index = data.get('camera_index', 0)
                        if type(index) is not int or not 0 <= index <= 20:
                            raise ValueError('Invalid camera')
                        if self.runtime and not await asyncio.to_thread(self.runtime.stop):
                            raise ValueError('Camera cũ chưa dừng. Hãy đóng lần chạy trước.')
                        self.runtime = PoseRuntime(index)
                        self.runtime.start()
                    elif action == 'stop':
                        if self.runtime:
                            await asyncio.to_thread(self.runtime.stop)
                        await websocket.send(json.dumps({'phase':'stopped', 'message':'Đã đóng camera cơ thể.'}))
                    elif action == 'preview':
                        if type(data.get('enabled')) is not bool:
                            raise ValueError('Invalid preview')
                        if self.runtime:
                            self.runtime.want_preview = data['enabled']
                    else:
                        raise ValueError('Unknown command')
                except (ValueError, TypeError):
                    await websocket.send(json.dumps({'phase':'error', 'message':'Lệnh nhận diện cơ thể không hợp lệ.'}))
        finally:
            sender.cancel()
            await asyncio.gather(sender, return_exceptions=True)
            if self.runtime:
                await asyncio.to_thread(self.runtime.stop)
            self.owner = None

    async def send(self, websocket):
        previous = preview = None
        while True:
            runtime = self.runtime
            if runtime and runtime.latest is not previous:
                previous = runtime.latest
                await websocket.send(json.dumps(previous))
            if runtime and runtime.want_preview and runtime.preview is not None and runtime.preview is not preview:
                preview = runtime.preview
                await websocket.send(preview)
            await asyncio.sleep(.04)


async def run(port):
    from websockets.asyncio.server import serve
    service = PoseServer()
    async with serve(service.handler, '127.0.0.1', port,
                     origins=[None, 'http://127.0.0.1:8080', 'http://localhost:8080'], max_size=2048, max_queue=4):
        print(f'MOTION_SERVICE_READY ws://127.0.0.1:{port}', flush=True)
        await asyncio.Future()


if __name__ == '__main__':
    configure_console()
    parser = argparse.ArgumentParser()
    parser.add_argument('--port', type=int, default=8767)
    args = parser.parse_args()
    if not 0 < args.port < 65536:
        parser.error('Invalid port')
    logging.basicConfig(level=logging.INFO)
    try:
        asyncio.run(run(args.port))
    except KeyboardInterrupt:
        pass
