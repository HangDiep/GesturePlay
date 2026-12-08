# GesturePlay 1.2 — Hành trình & Vận động

Thư mục này tập hợp bản mở rộng để dễ tìm. Mã mới nằm riêng trong
`../flutter_app/lib/expedition/`; không nhân bản toàn bộ dự án hoặc thông tin `.env`.

## Mở bản mới

1. Đóng lần chạy cũ. Chạy `npm run web` ở thư mục `D:\GesturePlay` hoặc mở `Chay_Ban_MoRong.bat` trong thư mục này.
2. Vào game → **Hành trình · Bộ sưu tập**.
3. Bật **Chơi Hành trình trong lượt tiếp theo**; chọn **Ngồi thoải mái** hoặc **Đứng vận động**.
4. Quay về trang chính → **Bắt đầu sinh tồn**. Tắt Hành trình để chơi luật sinh tồn cũ. Thực hành vẫn có 11 bài cũ.

Web: http://127.0.0.1:8080. API tài khoản: http://127.0.0.1:8000.
Web mặc định nhận diện trực tiếp bằng GPU trình duyệt; xem [bảng thông số và cách dùng GPU](WEB_GPU.md).
Python tay 8766 / cơ thể 8767 là chế độ dự phòng bằng `npm run web -- --python`. Camera chỉ mở khi chọn chế độ tương ứng.

## Có trong bản này

- Một map phố cổ, ba nhiệm vụ trong 180 giây: **Tín hiệu** lấy 3 linh kiện rồi đứng yên, ngừng bắn sửa bộ đàm ở điểm thoát trong 3 giây; **Hồ sơ** lấy đủ hồ sơ theo thứ tự 1→2→3 rồi sơ tán; **Tiếp tế** mang 3 kiện hàng tới điểm thoát, khi mang hàng đi chậm hơn 15% và gây tiếng động lớn hơn. Vị trí/tuyến đi thay đổi theo lượt mới. Chơi lại sau khi thua dùng cùng seed để luyện tuyến cũ.
- Vật phẩm nhiệm vụ và điểm thoát có vòng sáng trong thế giới, dấu màu trên bản đồ. Đi gần để thu hồi; không thắng chỉ vì chờ hết giờ. Điểm tăng theo vật phẩm mang được.
- Sáu huy hiệu; bốn biến thể màu nhân vật/súng/vệt đạn, trong đó ba biến thể cần huy hiệu. Đây là thay màu sprite, bọc màu nòng súng và vệt đạn, chưa phải bộ sprite trang phục mới. Không tăng chỉ số chiến đấu.
- Tiến trình theo mã lượt để gửi lại không cộng trùng. Thua vẫn giữ tiến trình thu hồi, hạ boss và lướt né. Kỷ lục tách theo nhiệm vụ, độ khó và tư thế chơi.
- Bộ sưu tập giữ trên thiết bị theo tài khoản; kết quả có dữ liệu Hành trình đi cùng hệ thống lịch sử/outbox hiện có. Đăng nhập trên thiết bị khác và tải lịch sử sẽ khôi phục các huy hiệu. Ngoại hình đang chọn/cách chơi vẫn là thiết lập riêng trên từng thiết bị.
- Chơi ngồi có tăng độ nhạy chuyển động nhỏ và hỗ trợ bắn tùy chọn. Hỗ trợ chỉ chọn quái gần hướng ngắm, trong tầm, có đường ngắm; không tự bắn xuyên nhà, không tự nạp đạn.
- Chơi vận động nhận 33 điểm cơ thể bằng Pose Landmarker Lite, chạy riêng thay cho model bàn tay. Web ưu tiên GPU trong worker, Android dùng CameraX/MediaPipe trực tiếp. Không cần Python để nhận cơ thể trên APK.
- Bỏ nhận diện hoặc gói ảnh quá cũ sẽ tạm dừng. Đóng preview khi đang chơi để giảm xử lý ảnh.
- Migration `004_expedition.sql` bổ sung metadata nhiệm vụ và trường `in_game_camera`, sửa nguyên nhân API trả 422 khi lưu thiết lập camera.

## Điều khiển vận động

Đặt camera cố định để thấy rõ vai, hai cổ tay, hông, đầu gối và chân. Đứng ở vị trí thoải mái rồi bấm **Hiệu chỉnh tại đây**. Giao diện vẽ khung cơ thể để kiểm tra.

| Hành động | Cử động |
|---|---|
| Đi ngang | Dịch hông nhẹ sang trái/phải; về giữa để dừng |
| Đi lên/xuống trên màn hình | Cổ tay phải cao hơn vai / thấp hơn hông; đưa về giữa để dừng |
| Ngắm | Vị trí cổ tay phải so với vai |
| Bắn | Hỗ trợ bắn hoạt động khi ngắm đúng quái; có hao đạn, vẫn cần nạp |
| Lướt né | Bước ngang nhanh; trở lại vùng giữa trước khi né lần tiếp; dùng hồi chiêu của game |
| Ngồi/đứng | Hạ hông / trở lại tư thế đã hiệu chỉnh |
| Tương tác hoặc nạp đạn | Cổ tay trái gần vai trái 0,6 giây: tương tác nếu gần cửa/kho, nếu không thì nạp |
| Băng bó | Cổ tay trái cao hơn vai 0,6 giây rồi hạ; giữ yên để băng bó xong |
| Tạm dừng | Chắp hai cổ tay trước ngực 0,8 giây |
| Tiếp tục | Mở hai tay sang bên rồi chắp hai cổ tay trước ngực 0,8 giây |

Các nút cảm ứng/bàn phím cho túi đồ, bản đồ, đổi súng vẫn có thể sử dụng. Nhận diện nhảy và né sóng bằng nhảy chưa bật; cần đo thực tế trước khi mở rộng. Bản này không đưa ra chỉ số calo hoặc cam kết lợi ích sức khỏe.

## Các tệp chính

| Đường dẫn từ thư mục dự án | Nhiệm vụ |
|---|---|
| `flutter_app/lib/expedition/mission.dart` | Tuyến nhiệm vụ, thu hồi, điều kiện sơ tán |
| `flutter_app/lib/expedition/progress.dart` | Huy hiệu, mở khóa, kỷ lục, lưu theo tài khoản |
| `flutter_app/lib/expedition/page.dart` | Giao diện Hành trình và bộ sưu tập |
| `flutter_app/lib/expedition/assist.dart` | Hỗ trợ bắn và ngắm bằng chuyển động nhỏ |
| `flutter_app/lib/expedition/motion.dart` | Kết nối cơ thể, độ mới dữ liệu, cử động |
| `flutter_app/lib/expedition/motion_setup.dart` | Camera, khung cơ thể, hiệu chỉnh |
| `motion_service/` | Dịch vụ nhận cơ thể trên laptop |
| `flutter_app/android/app/src/main/kotlin/vn/gestureplay/gestureplay/NativePoseCamera.kt` | Nhận cơ thể trực tiếp trên Android |
| `database/004_expedition.sql` | Cập nhật PostgreSQL, giữ dữ liệu cũ |
| `flutter_app/test/expedition/` | Kiểm thử logic và giao diện mới |

## Máy mới / database cũ

Chạy `npm run api:init`, rồi khởi động lại API bằng `npm run api` nếu đang dùng một terminal API riêng. Migration không xóa tài khoản hay lịch sử. Không đưa `.env` vào APK.

Model chính thức của Google được đóng gói sẵn trong `models/pose_landmarker_lite.task`:
5.777.746 byte; SHA256 `59929e1d1ee95287735ddd833b19cf4ac46d29bc7afddbbf6753c459690d574a`.
Nếu thiếu model khi lấy mã trên máy khác: `python tools/download_pose_model.py`.

APK, ảnh xem trước và kết quả kiểm tra được đặt trong các thư mục con tương ứng sau khi dựng xong. Chưa đánh giá độ trễ/độ thoải mái thực tế của chế độ cơ thể trên Realme C55 trong lượt làm việc này.
