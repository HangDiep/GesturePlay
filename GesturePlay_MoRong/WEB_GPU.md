# Nhận diện web bằng GPU và bảng thông số

## Chạy

Ở thư mục `D:\GesturePlay`, chạy `npm run web`, mở http://127.0.0.1:8080.
Bản web mặc định dùng MediaPipe ngay trong trình duyệt, ưu tiên GPU. Không chạy
hai dịch vụ Python nhận diện trong chế độ này. API tài khoản vẫn là dịch vụ riêng.

Vào **Kết nối tay** → **Xử lý nhận diện** → **Đồ họa (GPU)** hoặc **Tự động tăng tốc**
→ **Kết nối**. Một tay/hai tay và hiệu chỉnh chụm vẫn giữ cách dùng cũ.
Trong menu/pause có nút **Thông số FPS / GPU**. Khi chơi có thể bấm dòng FPS
ở khung webcam để mở bảng; game tạm dừng khi xem.

Với Hành trình → Đứng vận động, màn hiệu chỉnh cơ thể cũng có bảng thông số.
Đây vẫn là hai chế độ camera thay thế nhau, chưa nhận tay và cơ thể đồng thời.

## Thông số

| Mục | Ý nghĩa |
|---|---|
| Bộ xử lý / renderer | Delegate đang chạy và tên GPU do WebGL cung cấp; không gán sẵn RTX 3050 |
| FPS camera | Số khung hình camera quan sát được mỗi giây |
| FPS nhận diện | Số kết quả mô hình trả về mỗi giây |
| Chạy mô hình | Thời gian `detectForVideo`, không gồm toàn bộ luồng camera |
| Độ trễ ảnh → kết quả | Ước tính từ lúc lấy ảnh trong ứng dụng đến khi nhận kết quả; chưa gồm trễ cảm biến, đếm thời gian cử chỉ và hiển thị màn hình |
| Độ trễ p95 | 95% kết quả trong cửa sổ tối đa 90 khung gần nhất không vượt quá số này |
| Ảnh camera / phân tích | Độ phân giải thực tế của stream và ảnh đưa vào nhận diện |
| Độ nhạy ngắm / di chuyển | Hệ số điều khiển đang chọn, không phải FPS hoặc độ chính xác |
| Độ rõ ảnh | Phương sai Laplacian trên ảnh nhỏ 96×72, lấy mẫu tối đa 2 lần/giây, ưu tiên vùng tay/cơ thể. Nền, ánh sáng và nhiễu cũng ảnh hưởng; không phải phần trăm nhận đúng |
| Độ sáng | Mức sáng trung bình, thang 0–255 |

Không có số đo thì hiện **Chưa đo**; kết quả cũ được đánh dấu. Có thể sao chép
chẩn đoán từ Kết nối tay hoặc khung webcam để kiểm tra máy thực tế.

## GPU và CPU

- `Tự động`: thử GPU trước; nếu khởi tạo GPU không được thì dùng CPU và hiển thị lý do.
- `Đồ họa (GPU)`: yêu cầu GPU. Nếu không khởi tạo được, báo lỗi rõ để người dùng chọn lại; không âm thầm gắn nhãn GPU cho CPU.
- `Tương thích (CPU)`: xử lý mô hình bằng WebAssembly CPU.
- Trình duyệt được yêu cầu GPU hiệu năng cao. Windows/driver vẫn quyết định GPU nào được cấp. Nếu bảng hiện Intel thay vì RTX, chọn hiệu năng cao cho đúng Edge/Chrome trong Settings → System → Display → Graphics rồi khởi động lại trình duyệt.
- Khi trình duyệt chỉ cung cấp SwiftShader/đồ họa phần mềm, không báo đó là card GPU thật.
- Lỗi lúc đang chạy, mất camera hoặc kết quả quá cũ sẽ ngắt điều khiển/tạm dừng; bấm kết nối lại để thử.
- Chuyển sang bàn phím, đóng nguồn hoặc chuyển chế độ nhận diện sẽ giải phóng camera/worker. Preview tối đa 4 FPS và có thể tắt độc lập; nhận diện không chờ nén JPEG.

CPU vẫn đọc ảnh, xử lý cử chỉ và luật game. FPS/độ trễ khi chơi phụ thuộc máy,
nguồn điện, camera và tải GPU; kết quả ảnh mẫu không phải cam kết FPS khi chơi.

## Các tệp

| Tệp | Vai trò |
|---|---|
| `flutter_app/web/vision/vision_manager.js` | Camera, vòng lấy khung hình, đo FPS/độ trễ, quản lý quyền sở hữu camera |
| `flutter_app/web/vision/vision_worker.js` | MediaPipe GPU/CPU ngoài luồng Flutter, 21 điểm tay hoặc 33 điểm cơ thể |
| `flutter_app/web/vision/image_quality.mjs` | Chỉ số chi tiết cạnh và độ sáng |
| `flutter_app/lib/services/browser_vision_source*.dart` | Kết nối sự kiện web với Flutter |
| `flutter_app/lib/services/native_hand_processor.dart` | Dùng lại logic cử chỉ/hiệu chỉnh/phân vai như Android |
| `flutter_app/lib/services/vision_metrics.dart` | Đọc và định dạng số đo |
| `flutter_app/lib/services/vision_performance_panel.dart` | Bảng thông số |
| `scripts/prepare-web-vision.mjs` | Chép thư viện MediaPipe 0.10.32 và model vào web để không tải CDN khi chơi |

## Cài trên máy khác / dựng web

Chạy `npm install` một lần. `npm run web` tự chuẩn bị thư viện và model cục bộ.
Nếu dùng lệnh Flutter trực tiếp, chạy `npm run web:prepare` trước.
Chế độ Python cũ vẫn có bằng `npm run web -- --python` để đối chiếu.

## Kiểm chứng

- Bộ kiểm thử Flutter: nguồn camera web giả lập, một tay bắn/hiệu chỉnh, hai tay, mất tín hiệu, nguồn cơ thể, bảng thông số màn hình hẹp.
- Browser smoke: Edge mới riêng biệt, camera giả, xác minh renderer NVIDIA RTX 3050; không truy cập webcam hoặc phiên trình duyệt thật của người dùng.
- Ảnh mẫu Google: 21 điểm tay, hai tay trái/phải, 33 điểm cơ thể; kết quả tay đi qua chính bộ xử lý Dart. Kiểm tra CPU chủ động và CPU dự phòng khi chỉ có đồ họa phần mềm.
- Bản web release: vào trải nghiệm, bật bàn tay, mở bảng thông số, bắt đầu sinh tồn và kiểm tra GPU vẫn trả kết quả.
- Chưa đo chuyển động tay thực của người dùng hoặc độ trễ từ cảm biến tới màn hình.
- Không dựng hoặc thay APK trong lần thay đổi này.

Lặp lại thử nghiệm ảnh mẫu (cần Dart trong PATH):

```powershell
.\.venv\Scripts\python.exe tools/prepare_web_vision_fixtures.py
dart compile js tests/web_vision/processor_probe.dart -o .cache/web-vision-processor-probe.js
node --test tests/web_vision/image_quality.test.mjs
node tests/web_vision/fixture_smoke.mjs
```

Các ảnh thử lấy từ `storage.googleapis.com/mediapipe-assets`, lưu riêng trong `.cache`.
Log và ảnh chụp kiểm tra cũng ở `.cache/web-vision-*`.
