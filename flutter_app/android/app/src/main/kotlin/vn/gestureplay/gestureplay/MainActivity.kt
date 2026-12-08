package vn.gestureplay.gestureplay

import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import android.content.pm.PackageManager

class MainActivity : FlutterActivity() {
    private var hands: NativeHandCamera? = null
    private var pose: NativePoseCamera? = null
    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        hands = NativeHandCamera(this, flutterEngine.dartExecutor.binaryMessenger)
        pose = NativePoseCamera(this, flutterEngine.dartExecutor.binaryMessenger)
    }
    override fun onResume() { super.onResume(); hands?.onResume(); pose?.onResume() }
    override fun onPause() { hands?.onPause(); pose?.onPause(); super.onPause() }
    override fun onDestroy() { hands?.close(); hands = null; pose?.close(); pose = null; super.onDestroy() }
    override fun onRequestPermissionsResult(requestCode: Int, permissions: Array<out String>, grantResults: IntArray) {
        super.onRequestPermissionsResult(requestCode, permissions, grantResults)
        if (requestCode == NativeHandCamera.CAMERA_PERMISSION_REQUEST) {
            hands?.onPermissionResult(grantResults.isNotEmpty() && grantResults[0] == PackageManager.PERMISSION_GRANTED)
        }
        if (requestCode == NativePoseCamera.PERMISSION) {
            pose?.onPermissionResult(grantResults.isNotEmpty() && grantResults[0] == PackageManager.PERMISSION_GRANTED)
        }
    }
}
