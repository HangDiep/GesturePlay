package vn.gestureplay.gestureplay

import android.Manifest
import android.content.pm.PackageManager
import android.graphics.Bitmap
import android.graphics.Matrix
import android.os.Handler
import android.os.Looper
import android.os.SystemClock
import android.util.Size
import androidx.camera.core.CameraSelector
import androidx.camera.core.ImageAnalysis
import androidx.camera.lifecycle.ProcessCameraProvider
import androidx.core.content.ContextCompat
import com.google.mediapipe.framework.image.BitmapImageBuilder
import com.google.mediapipe.tasks.core.BaseOptions
import com.google.mediapipe.tasks.core.Delegate
import com.google.mediapipe.tasks.vision.core.RunningMode
import com.google.mediapipe.tasks.vision.poselandmarker.PoseLandmarker
import com.google.mediapipe.tasks.vision.handlandmarker.HandLandmarker
import kotlin.math.hypot
import io.flutter.embedding.android.FlutterActivity
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.EventChannel
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import java.io.ByteArrayOutputStream
import java.util.concurrent.Executors
import java.util.concurrent.atomic.AtomicBoolean
import kotlin.math.max

/** Exclusive alternative to the hand camera: CPU lite model, one in-flight frame. */
class NativePoseCamera(private val activity: FlutterActivity, messenger: BinaryMessenger) :
    MethodChannel.MethodCallHandler, EventChannel.StreamHandler {
    companion object { const val PERMISSION = 7090 }
    private val methods = MethodChannel(messenger, "gestureplay/native_pose")
    private val events = EventChannel(messenger, "gestureplay/native_pose/events")
    private val main = Handler(Looper.getMainLooper())
    private val worker = Executors.newSingleThreadExecutor()
    private val cameraWorker = Executors.newSingleThreadExecutor()
    private val busy = AtomicBoolean(false)
    private var sink: EventChannel.EventSink? = null
    private var provider: ProcessCameraProvider? = null
    private var analysis: ImageAnalysis? = null
    private var model: PoseLandmarker? = null
    private var handModel: HandLandmarker? = null
    @Volatile private var generation = 0
    @Volatile private var wanted = false
    @Volatile private var foreground = false
    @Volatile private var preview = true
    private var cameraIndex = 0
    private var lastFrame = 0L
    private var lastPreview = 0L
    private var sequence = 0
    init { methods.setMethodCallHandler(this); events.setStreamHandler(this) }
    override fun onListen(arguments: Any?, eventSink: EventChannel.EventSink) { sink = eventSink }
    override fun onCancel(arguments: Any?) { sink = null; wanted = false; stop() }
    override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        when (call.method) {
            "start" -> {
                stop(); wanted = true; preview = true
                cameraIndex = (call.argument<Int>("camera_index") ?: 0).coerceIn(0, 1)
                start(); result.success(null)
            }
            "stop" -> { wanted = false; stop(); result.success(null) }
            "preview" -> { preview = call.argument<Boolean>("enabled") == true; result.success(null) }
            else -> result.notImplemented()
        }
    }
    private fun emit(value: Map<String, Any?>, token: Int = generation) {
        main.post { if (token == generation) sink?.success(value) }
    }
    fun onResume() { foreground = true; if (wanted) start() }
    fun onPause() { foreground = false; stop() }
    fun onPermissionResult(granted: Boolean) {
        if (granted && wanted) start()
        else emit(mapOf("phase" to "error", "message" to "Cần cho phép camera để nhận diện cơ thể."))
    }
    private fun start() {
        if (!wanted || !foreground || analysis != null) return
        if (ContextCompat.checkSelfPermission(activity, Manifest.permission.CAMERA) != PackageManager.PERMISSION_GRANTED) {
            activity.requestPermissions(arrayOf(Manifest.permission.CAMERA), PERMISSION); return
        }
        val token = ++generation
        emit(mapOf("message" to "Đang nạp nhận diện cơ thể…"), token)
        worker.execute {
            try {
                val created = PoseLandmarker.createFromOptions(activity.applicationContext,
                    PoseLandmarker.PoseLandmarkerOptions.builder()
                        .setBaseOptions(BaseOptions.builder().setModelAssetPath("pose_landmarker_lite.task").setDelegate(Delegate.CPU).build())
                        .setRunningMode(RunningMode.VIDEO).setNumPoses(1)
                        .setMinPoseDetectionConfidence(.5f).setMinPosePresenceConfidence(.5f)
                        .setMinTrackingConfidence(.5f).setOutputSegmentationMasks(false).build())
                val hands = try {
                    HandLandmarker.createFromOptions(activity.applicationContext,
                        HandLandmarker.HandLandmarkerOptions.builder()
                            .setBaseOptions(BaseOptions.builder().setModelAssetPath("hand_landmarker.task").setDelegate(Delegate.CPU).build())
                            .setRunningMode(RunningMode.VIDEO).setNumHands(2)
                            .setMinHandDetectionConfidence(.5f).setMinHandPresenceConfidence(.5f)
                            .setMinTrackingConfidence(.5f).build())
                } catch (error: Throwable) { created.close(); throw error }
                if (token != generation) { created.close(); hands.close(); return@execute }
                model = created
                handModel = hands
                main.post { if (token == generation && wanted && foreground) bind(token) }
            } catch (error: Exception) {
                emit(mapOf("phase" to "error", "message" to "Không nạp được nhận diện cơ thể. Hãy kết nối lại."), token)
            } catch (error: LinkageError) {
                emit(mapOf("phase" to "error", "message" to "Thiết bị chưa nạp được thư viện cơ thể."), token)
            }
        }
    }
    private fun bind(token: Int) {
        val future = ProcessCameraProvider.getInstance(activity)
        future.addListener({
            if (token != generation || !wanted || !foreground) return@addListener
            try {
                val cameraProvider = future.get(); provider = cameraProvider
                val useCase = ImageAnalysis.Builder().setTargetResolution(Size(640, 480))
                    .setBackpressureStrategy(ImageAnalysis.STRATEGY_KEEP_ONLY_LATEST).build()
                analysis = useCase; lastFrame = 0; lastPreview = 0; sequence = 0
                useCase.setAnalyzer(cameraWorker) { frame ->
                    val now = SystemClock.uptimeMillis()
                    if (token != generation || !wanted || now - lastFrame < 100 || !busy.compareAndSet(false, true)) {
                        frame.close(); return@setAnalyzer
                    }
                    lastFrame = now
                    val captured = System.currentTimeMillis()
                    try {
                        val raw = frame.toBitmap()
                        val scale = minOf(1f, 480f / max(raw.width, raw.height))
                        val matrix = Matrix().apply {
                            postRotate(frame.imageInfo.rotationDegrees.toFloat())
                            postScale(-scale, scale)
                        }
                        val bitmap = Bitmap.createBitmap(raw, 0, 0, raw.width, raw.height, matrix, true)
                        if (bitmap !== raw) raw.recycle()
                        frame.close()
                        worker.execute {
                            try {
                                if (token != generation) return@execute
                                val detector = model ?: return@execute
                                val w = bitmap.width; val h = bitmap.height
                                if (preview && now - lastPreview > 300) {
                                    lastPreview = now
                                    val small = Bitmap.createScaledBitmap(bitmap, max(1, w / 2), max(1, h / 2), true)
                                    val bytes = ByteArrayOutputStream().use { out -> small.compress(Bitmap.CompressFormat.JPEG, 60, out); out.toByteArray() }
                                    small.recycle()
                                    emit(mapOf("type" to "preview", "bytes" to bytes), token)
                                }
                                val image = BitmapImageBuilder(bitmap).build()
                                val started = SystemClock.uptimeMillis()
                                val (detection, hands) = try {
                                    Pair(detector.detectForVideo(image, now), handModel?.detectForVideo(image, now))
                                } finally { image.close() }
                                var leftPinchRatio: Double? = null
                                // Mirrored frame: raw Right corresponds to user's Left, as in NativeHandCamera.
                                val candidates = if (hands != null) hands.handedness().indices.filter { i ->
                                    hands.handedness()[i].firstOrNull()?.let {
                                        it.categoryName().equals("Right", true) && it.score() >= .7f
                                    } == true
                                } else emptyList()
                                if (hands != null && candidates.size == 1) {
                                    val marks = hands.landmarks()[candidates.first()]
                                    fun distance(a: Int, b: Int): Double = hypot(
                                        (marks[a].x() - marks[b].x()).toDouble() * w,
                                        (marks[a].y() - marks[b].y()).toDouble() * h)
                                    val palm = distance(5, 17)
                                    if (palm > 8) leftPinchRatio = distance(4, 8) / palm
                                }
                                var rightHandWrist: List<Double>? = null
                                val rightCandidates = if (hands != null) hands.handedness().indices.filter { i ->
                                    hands.handedness()[i].firstOrNull()?.let {
                                        it.categoryName().equals("Left", true) && it.score() >= .7f
                                    } == true
                                } else emptyList()
                                if (hands != null && rightCandidates.size == 1) {
                                    val index = rightCandidates.first()
                                    val wrist = hands.landmarks()[index][0]
                                    rightHandWrist = listOf(wrist.x().toDouble(), wrist.y().toDouble(),
                                        hands.handedness()[index].first().score().toDouble())
                                }
                                val processingMs = SystemClock.uptimeMillis() - started
                                val pose = detection.landmarks().firstOrNull()?.map {
                                    listOf(it.x().toDouble(), it.y().toDouble(), it.visibility().orElse(0f).toDouble())
                                } ?: emptyList()
                                emit(mapOf("type" to "pose", "seq" to ++sequence, "captured_at_ms" to captured,
                                    "width" to w, "height" to h, "pose" to pose,
                                    "left_pinch_ratio" to leftPinchRatio,
                                    "right_hand_wrist" to rightHandWrist, "hand_landmarks_available" to true,
                                    "processing_ms" to processingMs, "accelerator" to "cpu"), token)
                            } catch (error: Exception) {
                                emit(mapOf("phase" to "error", "message" to "Nhận diện cơ thể bị gián đoạn. Hãy kết nối lại."), token)
                            } finally {
                                if (!bitmap.isRecycled) bitmap.recycle()
                                busy.set(false)
                            }
                        }
                    } catch (error: Exception) {
                        frame.close(); busy.set(false)
                        emit(mapOf("phase" to "error", "message" to "Không đọc được ảnh camera."), token)
                    }
                }
                val selector = if (cameraIndex == 0) CameraSelector.DEFAULT_FRONT_CAMERA else CameraSelector.DEFAULT_BACK_CAMERA
                cameraProvider.bindToLifecycle(activity, selector, useCase)
            } catch (error: Exception) { emit(mapOf("phase" to "error", "message" to "Không mở được camera. Đóng ứng dụng khác đang dùng camera rồi thử lại."), token) }
        }, ContextCompat.getMainExecutor(activity))
    }
    private fun stop() {
        ++generation
        analysis?.let { useCase -> useCase.clearAnalyzer(); provider?.unbind(useCase) }
        analysis = null
        // Worker ordering keeps inference and closing on the same thread.
        worker.execute { model?.close(); model = null; handModel?.close(); handModel = null }
    }
    fun close() { wanted = false; stop(); sink = null; methods.setMethodCallHandler(null); events.setStreamHandler(null); cameraWorker.shutdown(); worker.shutdown() }
}
