package vn.gestureplay.gestureplay

import android.Manifest
import android.content.pm.PackageManager
import android.graphics.Bitmap
import android.graphics.Matrix
import android.os.Build
import android.os.Handler
import android.os.Looper
import android.os.SystemClock
import android.util.Log
import android.util.Size
import androidx.camera.core.CameraSelector
import androidx.camera.core.CameraState
import androidx.camera.core.ImageAnalysis
import androidx.camera.core.ImageProxy
import androidx.camera.lifecycle.ProcessCameraProvider
import androidx.core.content.ContextCompat
import androidx.lifecycle.LiveData
import androidx.lifecycle.Observer
import com.google.mediapipe.framework.image.BitmapImageBuilder
import com.google.mediapipe.tasks.core.BaseOptions
import com.google.mediapipe.tasks.core.Delegate
import com.google.mediapipe.framework.image.MPImage
import com.google.mediapipe.tasks.vision.core.RunningMode
import com.google.mediapipe.tasks.vision.handlandmarker.HandLandmarker
import io.flutter.embedding.android.FlutterActivity
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.EventChannel
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import java.io.ByteArrayOutputStream
import java.util.UUID
import java.util.concurrent.Executors
import java.util.concurrent.RejectedExecutionException
import java.util.concurrent.atomic.AtomicBoolean
import java.util.concurrent.atomic.AtomicInteger
import kotlin.math.max

/** One camera, one model, and a bounded analysis queue. No Python or network. */
class NativeHandCamera(
    private val activity: FlutterActivity,
    messenger: BinaryMessenger,
) : MethodChannel.MethodCallHandler, EventChannel.StreamHandler {
    companion object {
        const val CAMERA_PERMISSION_REQUEST = 7089
        private const val PREVIEW_INTERVAL_MS = 250L
        private const val ANALYSIS_EDGE = 480f
    }
    private val main = Handler(Looper.getMainLooper())
    private val worker = Executors.newSingleThreadExecutor()
    private val cameraWorker = Executors.newSingleThreadExecutor()
    private val modelLock = Any()
    private val inferenceBusy = AtomicBoolean(false)
    private val methods = MethodChannel(messenger, "gestureplay/native_hands")
    private val events = EventChannel(messenger, "gestureplay/native_hands/events")
    private var sink: EventChannel.EventSink? = null
    private val pending = mutableListOf<MethodChannel.Result>()
    private var provider: ProcessCameraProvider? = null
    private var analysis: ImageAnalysis? = null
    private var cameraStates: LiveData<CameraState>? = null
    private var cameraObserver: Observer<CameraState>? = null
    @Volatile private var landmarker: HandLandmarker? = null
    @Volatile private var generation = 0
    @Volatile private var running = false
    @Volatile private var preview = false
    @Volatile private var disposed = false
    private var wanted = false
    private var foreground = false
    private var starting = false
    private var permissionPending = false
    private var cameraIndex = 0
    private var requestedAccelerator = "auto"
    @Volatile private var activeAccelerator = "loading"
    @Volatile private var accelerationNote = ""
    @Volatile private var gpuUnavailable = false
    private var epoch = UUID.randomUUID().toString()
    private var lastTimestamp = -1L
    private var lastAnalysis = -1000L
    private var lastPreview = -1000L
    private var rateAt = 0L
    private val cameraCount = AtomicInteger(0)
    private var resultCount = 0
    private var cameraFps = 0.0
    private var resultFps = 0.0
    @Volatile private var lastFrameAt = 0L
    private var reportedResult = false
    private var cameraPhase = "stopped"
    private var trackerPhase = "stopped"
    private var trackerMessage = ""
    private var errorCode = ""

    init {
        methods.setMethodCallHandler(this)
        events.setStreamHandler(this)
    }

    override fun onListen(arguments: Any?, eventSink: EventChannel.EventSink) { sink = eventSink }
    override fun onCancel(arguments: Any?) {
        sink = null
        wanted = false
        stopActual("stopped", "Đã đóng camera điện thoại.")
        finishPending("cancelled", "Đã ngắt nhận diện.")
    }

    override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        when (call.method) {
            "connect" -> result.success(null)
            "start", "restart" -> {
                val index = call.argument<Int>("camera_index") ?: cameraIndex
                val accelerator = call.argument<String>("accelerator") ?: requestedAccelerator
                if (accelerator !in listOf("auto", "gpu", "cpu")) {
                    result.error("accelerator", "Chọn chế độ xử lý tự động, GPU hoặc CPU.", null)
                    return
                }
                if (index !in 0..1) {
                    result.error("camera_index", "Chọn camera trước hoặc camera sau.", null)
                    return
                }
                if (call.method == "restart" || cameraIndex != index || requestedAccelerator != accelerator) {
                    stopActual("stopped", "Đang mở lại camera.")
                    finishPending("cancelled", "Đang đổi camera.")
                }
                cameraIndex = index
                requestedAccelerator = accelerator
                wanted = true
                pending.add(result)
                ensureStarted()
            }
            "stop", "shutdown" -> {
                wanted = false
                stopActual("stopped", "Đã đóng camera điện thoại.")
                finishPending("cancelled", "Đã dừng nhận diện.")
                result.success(null)
            }
            "preview" -> {
                preview = call.argument<Boolean>("enabled") == true
                result.success(null)
            }
            else -> result.notImplemented()
        }
    }

    fun onResume() { foreground = true; ensureStarted() }
    fun onPause() {
        foreground = false
        stopActual("paused", "Camera tạm dừng khi ứng dụng ở nền.")
    }
    fun onPermissionResult(granted: Boolean) {
        permissionPending = false
        if (!wanted || disposed) return
        if (granted) ensureStarted() else {
            wanted = false
            stopActual("error", "Chưa có quyền camera. Cho phép Camera trong cài đặt ứng dụng rồi kết nối lại.", "camera_permission")
            finishPending("camera_permission", "Cần cho phép Camera để điều khiển bằng bàn tay.")
        }
    }

    private fun ensureStarted() {
        if (!wanted || !foreground || disposed) return
        if (running) { finishPending(); return }
        if (starting || permissionPending) return
        if (ContextCompat.checkSelfPermission(activity, Manifest.permission.CAMERA) != PackageManager.PERMISSION_GRANTED) {
            permissionPending = true
            state("starting", "starting", "Cho phép camera để nhận diện bàn tay.")
            activity.requestPermissions(arrayOf(Manifest.permission.CAMERA), CAMERA_PERMISSION_REQUEST)
            return
        }
        starting = true
        val token = ++generation
        epoch = UUID.randomUUID().toString()
        errorCode = ""
        trackerMessage = ""
        activeAccelerator = "loading"
        accelerationNote = ""
        state("starting", "starting", "Đang mở camera và nạp nhận diện hai tay…")
        // Opening the camera must not depend on model initialization succeeding.
        bindCamera(token)
        worker.execute {
            try {
                val preferred = requestedAccelerator
                val model = if (preferred == "cpu" || preferred == "auto" && gpuUnavailable) {
                    activeAccelerator = "cpu"
                    if (preferred == "auto") accelerationNote = "GPU chưa khả dụng ở lần thử trước; đang dùng CPU."
                    createModel(Delegate.CPU)
                } else {
                    try {
                        val gpu = createModel(Delegate.GPU)
                        gpuUnavailable = false
                        activeAccelerator = "gpu"
                        gpu
                    } catch (error: Exception) {
                        Log.w("GesturePlayHands", "GPU unavailable; using CPU", error)
                        gpuUnavailable = true
                        activeAccelerator = "cpu"
                        accelerationNote = "Không dùng được GPU; đang dùng CPU dự phòng."
                        createModel(Delegate.CPU)
                    } catch (error: LinkageError) {
                        Log.w("GesturePlayHands", "GPU library unavailable; using CPU", error)
                        gpuUnavailable = true
                        activeAccelerator = "cpu"
                        accelerationNote = "GPU không khả dụng; đang dùng CPU dự phòng."
                        createModel(Delegate.CPU)
                    }
                }
                publishModel(model, token)
            } catch (error: Exception) {
                main.post { trackerFailed(token, "model_load", "Không nạp được nhận diện bàn tay. Camera vẫn mở; bấm Kết nối lại để thử lại.", error) }
            } catch (error: LinkageError) {
                main.post { trackerFailed(token, "model_library", "Không nạp được thư viện nhận diện trên thiết bị này. Hãy gửi chẩn đoán để kiểm tra APK.", error) }
            }
        }
    }

    // Creation, warm-up, inference and close all run on this same worker:
    // MediaPipe's GPU delegate requires thread-affine GL resources.
    private fun createModel(delegate: Delegate): HandLandmarker {
        val base = BaseOptions.builder().setModelAssetPath("hand_landmarker.task").setDelegate(delegate)
        val model = HandLandmarker.createFromOptions(activity.applicationContext,
            HandLandmarker.HandLandmarkerOptions.builder().setBaseOptions(base.build())
                .setRunningMode(RunningMode.VIDEO).setNumHands(2)
                .setMinHandDetectionConfidence(0.5f).setMinHandPresenceConfidence(0.5f)
                .setMinTrackingConfidence(0.5f).build())
        val bitmap = Bitmap.createBitmap(224, 224, Bitmap.Config.ARGB_8888)
        val image = BitmapImageBuilder(bitmap).build()
        try {
            model.detectForVideo(image, 0)
        } catch (error: Exception) {
            closeModel(model)
            throw error
        } catch (error: LinkageError) {
            closeModel(model)
            throw error
        } finally { image.close() }
        return model
    }

    private fun publishModel(model: HandLandmarker, token: Int): Boolean {
        val accepted = synchronized(modelLock) {
            if (token != generation || disposed) false else { landmarker = model; true }
        }
        if (!accepted) { closeModel(model); return false }
        main.post {
            if (token == generation && !disposed) {
                trackerMessage = ""
                state(cameraPhase, "running", "Nhận diện đã sẵn sàng (${activeAccelerator.uppercase()}).")
            }
        }
        return true
    }

    private fun detect(model: HandLandmarker, image: MPImage, timestamp: Long, token: Int): com.google.mediapipe.tasks.vision.handlandmarker.HandLandmarkerResult? {
        try { return model.detectForVideo(image, timestamp) }
        catch (error: Exception) {
            if (activeAccelerator != "gpu") throw error
            Log.w("GesturePlayHands", "GPU inference failed; switching to CPU", error)
        } catch (error: LinkageError) {
            if (activeAccelerator != "gpu") throw error
            Log.w("GesturePlayHands", "GPU inference library failed; switching to CPU", error)
        }
        val ownsModel = synchronized(modelLock) {
            if (token == generation && landmarker === model) { landmarker = null; true } else false
        }
        // A concurrent pause may already own/queue this model's close.
        if (!ownsModel) return null
        closeModel(model)
        if (token != generation || disposed) return null
        gpuUnavailable = true
        activeAccelerator = "cpu"
        accelerationNote = "GPU bị gián đoạn; đã chuyển sang CPU dự phòng."
        val cpu = createModel(Delegate.CPU)
        if (!publishModel(cpu, token)) return null
        return cpu.detectForVideo(image, timestamp)
    }

    @Suppress("DEPRECATION")
    private fun bindCamera(token: Int) {
        val future = ProcessCameraProvider.getInstance(activity)
        future.addListener({
            if (token != generation || !wanted || !foreground || disposed) return@addListener
            try {
                val cameras = future.get()
                provider = cameras
                val selector = if (cameraIndex == 0) CameraSelector.DEFAULT_FRONT_CAMERA else CameraSelector.DEFAULT_BACK_CAMERA
                if (!cameras.hasCamera(selector)) throw IllegalStateException("Selected camera unavailable")
                val pipeline = ImageAnalysis.Builder()
                    .setTargetResolution(Size(640, 480))
                    .setTargetRotation(activity.windowManager.defaultDisplay.rotation)
                    // Convert only frames selected for analysis, instead of
                    // CameraX converting every camera frame to RGBA up front.
                    .setOutputImageFormat(ImageAnalysis.OUTPUT_IMAGE_FORMAT_YUV_420_888)
                    .setBackpressureStrategy(ImageAnalysis.STRATEGY_KEEP_ONLY_LATEST)
                    .build()
                pipeline.setAnalyzer(cameraWorker) { frame -> analyze(frame, token) }
                analysis = pipeline
                // FlutterActivity is a LifecycleOwner. CameraX also releases its
                // camera when this activity stops; onPause closes the model too.
                val camera = cameras.bindToLifecycle(activity, selector, pipeline)
                starting = false
                running = true
                rateAt = SystemClock.uptimeMillis()
                lastFrameAt = 0
                lastAnalysis = -1000
                lastPreview = -1000
                cameraCount.set(0)
                resultCount = 0
                reportedResult = false
                state("starting", trackerPhase, "Đang chờ hình đầu tiên từ camera…")
                val observer = Observer<CameraState> { status ->
                    if (token != generation || !running) return@Observer
                    status.error?.let { problem ->
                        val message = when (problem.code) {
                            CameraState.ERROR_CAMERA_IN_USE, CameraState.ERROR_MAX_CAMERAS_IN_USE -> "Camera đang được ứng dụng khác sử dụng. Đóng ứng dụng đó rồi kết nối lại."
                            CameraState.ERROR_CAMERA_DISABLED -> "Camera bị hệ thống tắt. Bật quyền truy cập Camera trong cài đặt điện thoại."
                            else -> "Camera không mở được phiên ghi hình. Bấm Kết nối lại hoặc thử Camera sau."
                        }
                        fail(token, message, IllegalStateException("CameraX ${problem.code}", problem.cause), "camera_state_${problem.code}")
                    }
                }
                cameraStates = camera.cameraInfo.cameraState
                cameraObserver = observer
                cameraStates?.observe(activity, observer)
                main.postDelayed({
                    if (token == generation && running && lastFrameAt == 0L) {
                        fail(token, "Không nhận được hình camera. Kiểm tra quyền Camera, đóng ứng dụng đang dùng camera hoặc thử Camera sau.", IllegalStateException("No camera frames in 10 seconds"), "camera_no_frames")
                    }
                }, 10000)
                finishPending()
            } catch (error: Exception) {
                fail(token, "Không mở được camera. Đóng ứng dụng khác đang dùng camera rồi thử lại.", error)
            }
        }, ContextCompat.getMainExecutor(activity))
    }

    private fun analyze(frame: ImageProxy, token: Int) {
        var raw: Bitmap? = null
        var image: Bitmap? = null
        try {
            if (!running || token != generation || disposed) return
            val now = SystemClock.uptimeMillis()
            cameraCount.incrementAndGet()
            if (lastFrameAt == 0L) main.post {
                if (token == generation && running) state("running", trackerPhase,
                    trackerMessage.ifEmpty { "Camera đã có hình. Đưa rõ bàn tay vào khung." })
            }
            lastFrameAt = now
            val interval = if (activeAccelerator == "gpu") 50L else 80L
            val shouldInfer = landmarker != null && !inferenceBusy.get() && now - lastAnalysis >= interval
            val shouldPreview = preview && now - lastPreview >= PREVIEW_INTERVAL_MS
            if (!shouldInfer && !shouldPreview) return
            val captured = System.currentTimeMillis()
            raw = frame.toBitmap()
            val scale = minOf(1f, ANALYSIS_EDGE / max(raw.width, raw.height))
            val matrix = Matrix().apply {
                postRotate(frame.imageInfo.rotationDegrees.toFloat())
                // Mirror exactly once, matching the desktop gesture protocol.
                // Downscale in the same transform, without an extra Bitmap.
                postScale(-scale, scale)
            }
            image = Bitmap.createBitmap(raw, 0, 0, raw.width, raw.height, matrix, true)
            val width = image.width
            val height = image.height
            // MPImage.close() owns and recycles its input Bitmap. Encode the
            // preview before giving the image to MediaPipe, including no-hand
            // frames, and never read the Bitmap after closing MPImage.
            if (preview && now - lastPreview >= PREVIEW_INTERVAL_MS) {
                lastPreview = now
                val previewScale = minOf(1.0, 240.0 / max(width, height))
                val small = Bitmap.createScaledBitmap(image, max(1, (width * previewScale).toInt()), max(1, (height * previewScale).toInt()), true)
                val bytes = ByteArrayOutputStream().use { output ->
                    small.compress(Bitmap.CompressFormat.JPEG, 65, output)
                    output.toByteArray()
                }
                if (small !== image) small.recycle()
                emit(mapOf("type" to "preview", "bytes" to bytes), token, previewOnly = true)
            }
            if (shouldInfer && token == generation && inferenceBusy.compareAndSet(false, true)) {
                lastAnalysis = now
                val ownedImage = image
                try {
                    worker.execute { recognize(ownedImage, captured, now, token) }
                    if (raw === ownedImage) raw = null
                    image = null // Ownership transferred; recognize/MPImage will close it.
                } catch (error: RejectedExecutionException) { inferenceBusy.set(false) }
            }
        } catch (error: Exception) {
            main.post { fail(token, "Không xử lý được hình camera. Bấm Kết nối lại để thử lại.", error) }
        } finally {
            if (image !== raw && image?.isRecycled == false) image.recycle()
            if (raw?.isRecycled == false) raw.recycle()
            frame.close()
        }
    }

    private fun recognize(image: Bitmap, captured: Long, started: Long, token: Int) {
        try {
            if (token != generation || !running || disposed) return
            val model = landmarker ?: return
            val width = image.width
            val height = image.height
            val timestamp = max(started, lastTimestamp + 1)
            lastTimestamp = timestamp
            val mpImage = BitmapImageBuilder(image).build()
            val result = try { detect(model, mpImage, timestamp, token) } finally { mpImage.close() }
            if (result == null || token != generation || !running) return
            val now = SystemClock.uptimeMillis()
            if (!reportedResult) {
                reportedResult = true
                // One success record per session, without images or landmarks.
                // This verifies inference in the actual R8-optimized APK too.
                Log.i("GesturePlayHands", "Tracking frame ready: ${width}x${height}, revision=gpu-perf-5, accelerator=$activeAccelerator, camera=$cameraIndex")
            }
            resultCount++
            if (now - rateAt >= 1000) {
                val seconds = (now - rateAt) / 1000.0
                cameraFps = cameraCount.getAndSet(0) / seconds
                resultFps = resultCount / seconds
                resultCount = 0
                rateAt = now
            }
            val hands = result.landmarks().mapIndexed { index, marks ->
                val category = result.handednesses().getOrNull(index)?.firstOrNull()
                mapOf("side" to (category?.categoryName()?.lowercase() ?: ""),
                    "score" to (category?.score()?.toDouble() ?: 0.0),
                    "landmarks" to marks.map { listOf(it.x().toDouble(), it.y().toDouble()) })
            }
            emit(mapOf("type" to "landmarks", "epoch" to epoch, "timestamp_ms" to timestamp,
                "captured_at_ms" to captured, "camera_phase" to "running", "tracker_phase" to "running",
                "width" to width, "height" to height, "hands" to hands,
                "processing_ms" to (now - started), "accelerator" to activeAccelerator,
                "acceleration_note" to accelerationNote,
                "camera_fps" to cameraFps, "result_fps" to resultFps), token)
        } catch (error: Exception) {
            main.post { trackerFailed(token, "model_inference", "Nhận diện bị gián đoạn. Bấm kết nối lại để thử lại.", error) }
        } catch (error: LinkageError) {
            main.post { trackerFailed(token, "model_library", "Thư viện nhận diện bị gián đoạn. Hãy thử chế độ CPU.", error) }
        } finally {
            if (!image.isRecycled) image.recycle()
            inferenceBusy.set(false)
        }
    }

    private fun emit(event: Map<String, Any?>, token: Int, previewOnly: Boolean = false) {
        main.post {
            if (!disposed && token == generation && running && (!previewOnly || preview)) sink?.success(event)
        }
    }
    private fun state(camera: String, tracker: String, message: String) {
        cameraPhase = camera
        trackerPhase = tracker
        if (!disposed) sink?.success(mapOf("type" to "state", "epoch" to epoch,
            "camera_phase" to camera, "tracker_phase" to tracker, "message" to message,
            "error_code" to errorCode, "device" to "${Build.MANUFACTURER} ${Build.MODEL}",
            "android_sdk" to Build.VERSION.SDK_INT, "native_revision" to "gpu-perf-5",
            "accelerator" to activeAccelerator, "acceleration_note" to accelerationNote,
            "camera_index" to cameraIndex,
            "captured_at_ms" to System.currentTimeMillis()))
    }
    private fun finishPending(code: String? = null, message: String = "") {
        val callbacks = pending.toList()
        pending.clear()
        callbacks.forEach { if (code == null) it.success(null) else it.error(code, message, null) }
    }
    private fun trackerFailed(token: Int, code: String, message: String, error: Throwable) {
        if (token != generation || disposed) return
        Log.e("GesturePlayHands", "$code: $message", error)
        errorCode = code
        trackerMessage = message
        val old = synchronized(modelLock) { landmarker.also { landmarker = null } }
        if (old != null) releaseModel(old)
        state(cameraPhase, "error", message)
    }
    private fun fail(token: Int, message: String, error: Exception, code: String = "camera_error") {
        if (token != generation || disposed) return
        Log.e("GesturePlayHands", message, error)
        stopActual("error", message, code)
        finishPending(code, message)
    }
    private fun stopActual(phase: String, message: String, code: String = "") {
        val old = synchronized(modelLock) { ++generation; landmarker.also { landmarker = null } }
        running = false
        starting = false
        errorCode = code
        cameraObserver?.let { observer -> cameraStates?.removeObserver(observer) }
        cameraObserver = null
        cameraStates = null
        analysis?.clearAnalyzer()
        analysis = null
        provider?.unbindAll()
        if (old != null) releaseModel(old)
        state(phase, if (phase == "error") "error" else "stopped", message)
    }
    private fun releaseModel(model: HandLandmarker) {
        try { worker.execute { closeModel(model) } }
        catch (_: RejectedExecutionException) { closeModel(model) }
    }
    private fun closeModel(model: HandLandmarker) {
        // A GPU graph which failed during inference can throw on close too.
        // Cleanup must not prevent the CPU fallback or kill the model worker.
        try { model.close() }
        catch (error: Exception) { Log.w("GesturePlayHands", "Model cleanup after graph error", error) }
        catch (error: LinkageError) { Log.w("GesturePlayHands", "Model library cleanup error", error) }
    }
    fun close() {
        wanted = false
        stopActual("stopped", "Đã đóng camera.")
        finishPending("cancelled", "Đã đóng ứng dụng.")
        disposed = true
        sink = null
        methods.setMethodCallHandler(null)
        events.setStreamHandler(null)
        // shutdown drains queued close operations; never block the UI thread.
        worker.shutdown()
        cameraWorker.shutdown()
    }
}
