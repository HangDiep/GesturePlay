package vn.gestureplay.gestureplay

import android.graphics.Bitmap
import android.graphics.Color
import androidx.test.ext.junit.runners.AndroidJUnit4
import androidx.test.platform.app.InstrumentationRegistry
import com.google.mediapipe.framework.image.BitmapImageBuilder
import com.google.mediapipe.tasks.core.BaseOptions
import com.google.mediapipe.tasks.vision.core.RunningMode
import com.google.mediapipe.tasks.vision.handlandmarker.HandLandmarker
import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Test
import org.junit.runner.RunWith

/** Runs the packaged model/native libraries on Android without camera or server. */
@RunWith(AndroidJUnit4::class)
class HandModelSmokeTest {
    @Test fun bundledModelRunsOfflineForTwoHands() {
        val context = InstrumentationRegistry.getInstrumentation().targetContext
        context.assets.open("hand_landmarker.task").use { assertTrue(it.available() > 1_000_000) }
        val model = HandLandmarker.createFromOptions(context,
            HandLandmarker.HandLandmarkerOptions.builder()
                .setBaseOptions(BaseOptions.builder().setModelAssetPath("hand_landmarker.task").build())
                .setRunningMode(RunningMode.VIDEO)
                .setNumHands(2)
                .build())
        val bitmap = Bitmap.createBitmap(640, 480, Bitmap.Config.ARGB_8888)
        bitmap.eraseColor(Color.BLACK)
        val image = BitmapImageBuilder(bitmap).build()
        try {
            val first = model.detectForVideo(image, 0)
            val next = model.detectForVideo(image, 50)
            assertEquals(0, first.landmarks().size)
            assertEquals(0, next.landmarks().size)
        } finally {
            image.close()
            model.close()
            bitmap.recycle()
        }
    }
}
