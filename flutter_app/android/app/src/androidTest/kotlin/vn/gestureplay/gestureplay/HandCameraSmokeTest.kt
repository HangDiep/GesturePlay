package vn.gestureplay.gestureplay

import android.Manifest
import android.os.Build
import androidx.test.core.app.ActivityScenario
import androidx.test.ext.junit.runners.AndroidJUnit4
import androidx.test.rule.GrantPermissionRule
import androidx.lifecycle.Lifecycle
import io.flutter.plugin.common.EventChannel
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import org.junit.Assert.assertTrue
import org.junit.Assert.assertFalse
import org.junit.Assert.assertEquals
import org.junit.Assume.assumeTrue
import org.junit.Rule
import org.junit.Test
import org.junit.runner.RunWith
import java.util.concurrent.CountDownLatch
import java.util.concurrent.TimeUnit
import java.util.concurrent.atomic.AtomicReference
import java.util.concurrent.atomic.AtomicBoolean

/** Uses only the emulator's emulated camera, never a laptop webcam. */
@RunWith(AndroidJUnit4::class)
class HandCameraSmokeTest {
    @get:Rule val cameraPermission: GrantPermissionRule = GrantPermissionRule.grant(Manifest.permission.CAMERA)

    @Test fun cameraPublishesPreviewAndFramesAcrossResume() {
        assumeTrue("Emulated camera test only", Build.MODEL.contains("sdk", ignoreCase = true))
        val preview = AtomicReference(CountDownLatch(5))
        val frames = AtomicReference(CountDownLatch(5))
        val diagnostic = AtomicReference("")
        val accelerator = AtomicReference("")
        val previewEnabled = AtomicBoolean(true)
        val unexpectedPreview = AtomicBoolean(false)
        val result = object : MethodChannel.Result {
            override fun success(value: Any?) {}
            override fun error(code: String, message: String?, details: Any?) { diagnostic.set("$code: $message") }
            override fun notImplemented() { diagnostic.set("Method unavailable") }
        }
        ActivityScenario.launch(MainActivity::class.java).use { scenario ->
            lateinit var source: NativeHandCamera
            scenario.onActivity { activity ->
                // Access the actual activity-owned source in the debug build,
                // including its real lifecycle wiring and model initialization.
                val field = MainActivity::class.java.getDeclaredField("hands")
                field.isAccessible = true
                source = field.get(activity) as NativeHandCamera
                source.onListen(null, object : EventChannel.EventSink {
                    override fun success(event: Any?) {
                        val data = event as? Map<*, *> ?: return
                        if (data["type"] == "state") diagnostic.set(data.toString())
                        (data["accelerator"] as? String)?.let { accelerator.set(it) }
                        if (data["type"] == "preview" && ((data["bytes"] as? ByteArray)?.size ?: 0) > 100) {
                            if (!previewEnabled.get()) unexpectedPreview.set(true)
                            preview.get().countDown()
                        }
                        if (data["type"] == "landmarks") frames.get().countDown()
                    }
                    override fun error(code: String, message: String?, details: Any?) { diagnostic.set("$code: $message") }
                    override fun endOfStream() {}
                })
                source.onMethodCall(MethodCall("preview", mapOf("enabled" to true)), result)
                source.onMethodCall(MethodCall("start", mapOf("camera_index" to 0)), result)
            }
            assertTrue("No preview: ${diagnostic.get()}", preview.get().await(30, TimeUnit.SECONDS))
            assertTrue("No frame data: ${diagnostic.get()}", frames.get().await(45, TimeUnit.SECONDS))
            assertTrue("Missing accelerator status", accelerator.get() in listOf("gpu", "cpu"))
            scenario.onActivity {
                source.onMethodCall(MethodCall("preview", mapOf("enabled" to false)), result)
                previewEnabled.set(false)
            }
            frames.set(CountDownLatch(5))
            assertTrue("Recognition stopped with preview off: ${diagnostic.get()}", frames.get().await(10, TimeUnit.SECONDS))
            assertFalse("Hidden preview is still being sent", unexpectedPreview.get())
            scenario.onActivity {
                previewEnabled.set(true)
                source.onMethodCall(MethodCall("preview", mapOf("enabled" to true)), result)
            }
            scenario.moveToState(Lifecycle.State.CREATED)
            preview.set(CountDownLatch(5))
            frames.set(CountDownLatch(5))
            scenario.moveToState(Lifecycle.State.RESUMED)
            assertTrue("No preview after resume: ${diagnostic.get()}", preview.get().await(30, TimeUnit.SECONDS))
            assertTrue("No frame after resume: ${diagnostic.get()}", frames.get().await(10, TimeUnit.SECONDS))
            preview.set(CountDownLatch(5))
            frames.set(CountDownLatch(5))
            scenario.onActivity { source.onMethodCall(MethodCall("restart", mapOf("camera_index" to 1, "accelerator" to "cpu")), result) }
            assertTrue("No rear camera preview: ${diagnostic.get()}", preview.get().await(30, TimeUnit.SECONDS))
            assertTrue("No rear camera frame: ${diagnostic.get()}", frames.get().await(10, TimeUnit.SECONDS))
            assertEquals("CPU selection ignored", "cpu", accelerator.get())
            scenario.onActivity { source.onMethodCall(MethodCall("stop", null), result) }
        }
    }
}
