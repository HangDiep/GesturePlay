# GesturePlay: điều khiển tay trực tiếp trên Android

Bản **1.1.4+11**:
- **Khung camera HUD mini góc màn hình**: Mặc định bật sẵn (`true`) cho cả chế độ Sinh tồn và Thực hành, hiển thị khung camera kèm khung xương bàn tay (skeleton tracking) và chỉ số FPS mượt mà. Đã sửa vị trí thông báo thị trấn (`town-notification`) dịch sang trái radar để không bao giờ đè lên khung camera.
- **Va chạm nhà cửa và kiến trúc kiên cố**: Mở rộng hộp va chạm (collision bounds) của toàn bộ nhà ở, cửa tiệm, kho hàng và cấu trúc kiên cố theo đúng chiều cao 2.5D phối cảnh isometric. Nhân vật và quái vật không còn đi xuyên qua mái nhà, tường hông hay lòng nhà; các kiến trúc này luôn giữ độ hiển thị rõ nét (100% opaque) thay vì bị mờ trong suốt như bóng ma. Các ngõ hẻm, vỉa hè và lòng đường vẫn rộng rãi, đảm bảo di chuyển thông suốt.

Bản **1.1.3**: thêm tùy chọn **Hiện camera góc nhỏ khi chơi** trong mục Cài đặt. Khi bật, khung hình camera kèm khung xương bàn tay (skeleton overlay) và chỉ số trạng thái/FPS sẽ hiển thị ở góc màn hình ngay trong trận để người chơi dễ dàng theo dõi vị trí bàn tay của mình mà không bị khuất giao diện. Người chơi cũng có thể mở Cài đặt trực tiếp từ menu Tạm dừng.

Bản **1.1.2+9**: chế độ một tay nắm giữ 3 giây rồi mở để **Bắt đầu/Tiếp tục**, có thanh đếm trên màn tạm dừng. Đã sửa phân biệt tay mở với trạng thái nhả chụm để tránh vào ván khi vẫn nắm. Xem [hướng dẫn một tay](ONE_HAND_CONTROLS.md).

Bản **1.1.1+8**: trong Thực hành, giữ nắm tay điều khiển (hai tay thì tay phải) **3 giây** để sang Sinh tồn có quái, rồi mở tay để ván chạy. Bài tập vẫn có nút bắt đầu riêng. Xem [thay đổi màn bắt đầu](SURVIVAL_ENTRY.md).

Android dùng **CameraX 1.4.2 + MediaPipe Hand Landmarker 0.10.35**, tối đa hai tay. Mô hình `models/hand_landmarker.task` có sẵn trong repository được đóng gói thành `assets/hand_landmarker.task` trong APK. Phần chơi bằng tay xử lý trên thiết bị; không cần Python, laptop, API hay PostgreSQL để nhận diện/chơi offline. Từ bản **1.1.0+7**, đăng nhập/lưu tài khoản dùng API/PostgreSQL riêng; xem [ACCOUNT_API.md](ACCOUNT_API.md). Những thay đổi ổn định nhận diện trong 1.0.5 vẫn được giữ.

Yêu cầu Android 7.0/API 24 trở lên và camera hoạt động. APK release hiện có thư viện nhận diện cho ARM64, ARMv7 và x86_64; hiệu năng camera/game cần kiểm tra trên điện thoại cụ thể.

## Cài và chơi

1. Chép `GesturePlay-Android-Hands-1.1.4.apk` (hoặc `GesturePlay-Android-Hands.apk`) trong thư mục `D:\GesturePlay\dist` sang điện thoại Android, mở để cài cập nhật bản thử. Bản 1.1.4 bật sẵn camera HUD mini góc màn hình và ngăn hoàn toàn việc đi xuyên qua nhà cửa. APK hiện dùng khóa ký debug của máy phát triển.
2. Mở **DEAD SIGNAL → Trải nghiệm giao diện** để vào game khi chưa ghép đăng nhập online.
3. Đặt điện thoại nằm ngang trên giá đỡ để camera trước thấy rõ cả hai bàn tay. Giữ đủ ánh sáng, hai tay tách nhau trong khung.
4. Chọn **Hai tay / Camera** và tự xác nhận quyền camera khi Android hỏi. Camera chỉ mở khi kết nối/chọn điều khiển tay, không mở khi đang dùng cảm ứng.
5. Giữ tay ổn định khoảng 0,6 giây. Nắm **tay phải khoảng 0,5 giây** để bắt đầu; sau đó mở rõ cả hai tay để ván chạy. Khi tạm dừng, dùng cùng cử chỉ nắm tay phải để tiếp tục.

Tay trái di chuyển, tay phải ngắm và chụm để bắn. Các cử chỉ đứng/ngồi/nằm, nạp/đổi súng, băng bó, tương tác/ẩn nấp, bảng chọn và tạm dừng giữ theo [hướng dẫn hai tay](TWO_HAND_CONTROLS.md). Có thể đổi vai hai tay trong thiết lập. Xác nhận Bắt đầu/Tiếp tục luôn dùng tay phải thật, kể cả khi đổi vai.

Trong **Kết nối tay**:

- Chọn **Camera trước** (mặc định) hoặc **Camera sau**, rồi Kết nối. Nếu camera đang mở, ứng dụng đóng camera cũ trước khi đổi.
- Xem camera, nhận diện, từng tay và vị trí điều khiển.
- Ghi tay mở, ghi tay chụm để hiệu chỉnh; điều chỉnh độ nhạy ngắm/di chuyển và đổi vai tay.
- Nếu đã từ chối quyền, cho phép Camera trong cài đặt ứng dụng rồi bấm Kết nối lại. Không cần cấp quyền micro cho nhận diện tay.
- Nếu không có hình: chọn Camera trước → Kết nối lại. Có thể thử Camera sau để phân biệt lỗi nguồn camera. Trạng thái phân biệt lỗi quyền, camera đang bị chiếm, không nhận được khung hình và lỗi mô hình nhận diện.
- Chọn **Xử lý nhận diện → Tự động tăng tốc**, rồi Kết nối. Ứng dụng thử GPU, tự chuyển CPU nếu không khởi động/sử dụng được GPU. Có thể chọn **Tương thích (CPU)** và bấm Kết nối để so sánh trên cùng máy.
- Nếu vẫn lỗi hoặc điều khiển tay còn giật, bấm **Sao chép chẩn đoán camera** ngay dưới hình camera tại màn chuẩn bị chơi hoặc trong Kết nối tay. Nội dung gồm phiên bản, loại điện thoại, Android SDK, nguồn/trạng thái camera, GPU/CPU thực dùng, lý do chuyển CPU, FPS nhận diện, thời gian xử lý ảnh, thời gian chờ gói mới và mã lỗi; không có ảnh camera hay mật khẩu. Phiên bản mới phải hiện `GesturePlay 1.0.5+6` và `gpu-perf-5` sau khi kết nối; bản này sửa phần Flutter và giữ bộ camera native của 1.0.4.

Ứng dụng đóng camera/mô hình khi ra nền, ngắt kết nối hoặc đóng ứng dụng; khi trở lại có thể mở lại camera đã chọn nhưng game vẫn cần tay mới ổn định và xác nhận tiếp tục. Ảnh nhận diện Android phải không quá 250 ms khi đến Flutter; mỗi kết quả hợp lệ có hạn chờ kết quả tiếp theo tối đa 250 ms kể từ lúc nhận. Kết quả báo mất tay hoặc tay giao nhau khó phân biệt sẽ ngừng điều khiển; mất luồng nhận diện quá hạn cũng ngừng. Từ mất tay quay về tư thế chụm không tạo thêm lần chọn: cần mở lại tay để kích hoạt thao tác mới.

## Dựng APK

PowerShell tại thư mục Flutter:

```powershell
$env:Path = "D:\android\flutter_windows_3.44.9-stable\flutter\bin;$env:Path"
cd D:\GesturePlay\flutter_app
flutter build apk --release
```

Kết quả: `D:\GesturePlay\flutter_app\build\app\outputs\flutter-apk\app-release.apk`. Có thể dùng `--split-per-abi` để xuất APK nhỏ hơn theo kiến trúc nếu đã biết loại điện thoại. Giữ thư mục `models` ở gốc repository khi dựng vì Android đóng gói mô hình từ đó; không cần tải mô hình lúc chơi.

Android mặc định chọn nguồn camera native. Nếu cố ý khai báo `--dart-define=HAND_SERVICE_URL=ws://10.0.2.2:8765`, ứng dụng dùng nguồn WebSocket/Python cho mục đích phát triển trên giả lập. Không dùng tham số đó cho APK điều khiển độc lập bằng camera điện thoại. Bản web/Windows tiếp tục nhận diện bằng Python như trước.

## Cách tích hợp

- `android/app/src/main/kotlin/vn/gestureplay/gestureplay/NativeHandCamera.kt`: quyền camera, lifecycle, CameraX giữ khung hình mới nhất, một bộ nhận diện chạy nền, mô hình hai tay. Camera yêu cầu khoảng 640 × 480 ở định dạng YUV; chỉ chuyển đổi những khung hình được chọn. Ảnh nhận diện có cạnh dài tối đa 480, giãn tối thiểu 80 ms giữa các lượt xử lý (tối đa 12,5 lần/giây); preview JPEG cạnh dài tối đa 240, tối đa 4 lần/giây. Đây là giới hạn cấu hình, không phải cam kết FPS thực tế. Camera được mở độc lập với kết quả khởi tạo mô hình; lỗi mô hình không đóng preview. Sau 10 giây không có khung hình đầu tiên, ứng dụng báo lỗi camera cụ thể.
- Xoay ảnh theo camera, soi gương một lần rồi gửi landmark và nhãn tay qua EventChannel. Preview và tọa độ dùng cùng ảnh để tâm/ngón trỏ trùng hình.
- `services/native_hand_processor.dart`: hình học bàn tay, sửa nhãn trái/phải theo ảnh soi gương, giữ vai theo vị trí gần nhất, chống lẫn tay, độ trễ, chụm có hai ngưỡng, nắm/thả có thời gian ổn định và hiệu chỉnh riêng từng tay. Xuất protocol-1 giống phần Python.
- `services/hand_bridge.dart`, `native_hand_source.dart`: chọn nguồn Android, nhận gói và lỗi quyền camera; phần điều khiển game tiếp tục dùng `TownHandInput` hiện có.

## Kiểm tra

Đã có 10 kiểm tra Flutter mới cho: vai tay và thời gian sẵn sàng, chụm/nắm độc lập, mất tay và kích hoạt lại, dữ liệu cũ/sai/thứ tự đảo, giao tay mơ hồ, thứ tự/nhãn mô hình thay đổi, hiệu chỉnh hai tay, tạm dừng/phiên camera mới, bridge camera đến nắm tay phải bắt đầu và lỗi quyền camera. Toàn bộ 243 kiểm tra Flutter đã đạt sau tích hợp.

Bài kiểm tra Android `HandModelSmokeTest` nạp đúng mô hình trong APK và chạy nhận diện với cấu hình hai tay trên ảnh đen, không yêu cầu camera hay server. Đây là kiểm tra thư viện native và mô hình có thể thực thi, không thay cho thử hai tay thật. Khi điện thoại sẵn sàng, cần kiểm tra hướng tay thực, độ trễ, chất lượng ánh sáng, tư thế camera và chơi trọn lượt.

Kết quả ngày 11/11/2026: `dart analyze lib test` sạch lỗi; 243 kiểm tra Flutter đạt; dựng web và APK release thành công. Kiểm tra mô hình Android đạt `OK (1 test)` trên giả lập API 37 bằng APK debug tương ứng bộ AndroidJUnitRunner. APK release đã kiểm tra có mô hình 7.819.105 byte cùng thư viện MediaPipe cho cả ba kiến trúc nêu trên; không chứa `.env`. Chưa xác nhận một lượt điều khiển bằng camera/tay thật trên điện thoại. Để chạy lại kiểm tra native, dùng cặp APK debug và debug-androidTest; không chạy bộ test debug lên APK release đã R8 tối ưu.

### Bản sửa camera 1.0.1

Người dùng báo Realme C55 đã cấp quyền nhưng chưa có hình. Đã tái hiện lỗi trong luồng camera thật của CameraX trên giả lập: `IllegalArgumentException: cannot use a recycled source in createBitmap`. `MPImage.close()` đã giải phóng Bitmap đầu vào trước bước tạo ảnh preview. Bản sửa tạo JPEG và lưu kích thước ảnh trước khi giao quyền sở hữu cho MediaPipe, không đọc lại Bitmap sau khi đóng MPImage và không recycle lại Bitmap đã giải phóng. Đây là lỗi đã xác nhận trong ứng dụng; chưa có log trực tiếp từ Realme để khẳng định thiết bị chỉ gặp duy nhất lỗi này.

Kiểm tra sau sửa: 245 kiểm tra Flutter đạt; phân tích mã không có vấn đề. Bộ Android đạt `OK (2 tests)` trên giả lập API 37: mô hình trong APK chạy offline; camera trước gửi liên tục ít nhất 5 preview và 5 gói kết quả, ứng dụng chuyển xuống nền rồi trở lại tiếp tục gửi hình/kết quả, đổi sang camera sau cũng gửi hình/kết quả. Trước khi sửa, kiểm tra camera này thất bại và log xác nhận lỗi Bitmap nêu trên. Camera giả lập dùng ảnh mô phỏng, không dùng webcam laptop. Chưa xác nhận nhận diện hai tay thật trên Realme C55.

### Bản sửa nhận diện 1.0.2

Sau khi cập nhật 1.0.1, người dùng xác nhận Realme RMX3710, SDK 35 có hình camera nhưng báo `model_load`. Đã tái hiện lỗi trên chính APK release 1.0.1 cài trên giả lập: protobuf báo thiếu `MediaPipeLoggingProto.SystemInfo.platform_`. Các kiểm tra Android debug trước đó không phát hiện lỗi này vì không chạy qua R8.

Thêm `android/app/proguard-rules.pro` vào cấu hình release: giữ tên/các trường của thông điệp protobuf-lite, giữ Flogger để hoạt động kiểm tra stack người gọi không bị tối ưu sai, giữ các callback/đối tượng Java mà MediaPipe truy cập qua JNI (gồm `ProtoUtil.SerializedMessage.typeName`). Chỉ giữ những phần cần cho runtime; R8 tiếp tục tối ưu APK. Các lỗi phát hiện trong lúc kiểm tra release bao gồm `Field platform_ ... not found`, `no caller found on the stack` và `NoSuchFieldError ... SerializedMessage.typeName`.

Nguồn quy tắc: [protobuf-lite](https://github.com/protocolbuffers/protobuf/blob/main/java/lite/proguard.pgcfg), [MediaPipe về release/R8](https://github.com/google-ai-edge/mediapipe/issues/5514), [MediaPipe JNI](https://github.com/google-ai-edge/mediapipe/blob/master/mediapipe/java/com/google/mediapipe/framework/proguard.pgcfg).

Kiểm tra ngày 11/11/2026 trên **đúng APK release 1.0.2 đã R8 tối ưu**, không dùng APK debug: cài lên giả lập API 37, vào Trải nghiệm giao diện với camera trước mô phỏng, mô hình nhận diện xử lý thành công khung hình 640 × 480. Giữ ứng dụng chạy hơn một phút, đưa xuống nền rồi mở lại; cùng tiến trình tiếp tục xử lý khung hình nhận diện và không có lỗi `GesturePlayHands`/`AndroidRuntime`. Nhật ký thành công `Tracking frame ready: 640x480, revision=model-fix-3, camera=0` ghi một lần cho mỗi phiên camera; không ghi ảnh hay tọa độ tay. Kết quả kiểm tra lưu trong `.cache/model-fix-release-logcat.log` và `.cache/model-fix-release-resume-logcat.log`.

12 kiểm tra Flutter cho nhận diện/bridge đạt; `dart analyze lib test` không có vấn đề. APK ký hợp lệ, mã phiên bản 3, có mô hình 7.819.105 byte và thư viện MediaPipe ARM64/ARMv7/x86_64; không chứa `.env`. File chuyển điện thoại: `dist/GesturePlay-Android-Hands-1.0.2.apk` (113.163.205 byte). File tên chung `dist/GesturePlay-Android-Hands.apk` cũng đã cập nhật cùng nội dung. Nhận diện tay thật và độ trễ trên Realme vẫn cần người dùng xác nhận sau khi cài cập nhật.

### Giảm tải điện thoại 1.0.3

Người dùng xác nhận game giật trên Realme khi bật tay, còn cảm ứng không gặp tình trạng tương tự. Những chỗ tăng tải trong bản trước: chuyển màu toàn bộ luồng camera sang RGBA trước khi chọn ảnh; chuyển đổi/xoay ảnh 640 × 480 tối đa 20 lần/giây; mã hóa/gửi/giải mã ảnh JPEG tối đa 8 lần/giây cả lúc không cần xem camera; cập nhật ảnh native qua trạng thái rỗng tạm thời; yêu cầu dựng lại giao diện thêm theo từng gói nhận diện dù game đã có ticker.

Bản 1.0.3 dùng YUV và chỉ chuyển màu ở khung hình được chọn, gộp xoay/soi gương/thu ảnh trong một phép biến đổi, giới hạn nhận diện 12,5 lần/giây và preview 4 lần/giây. Khi lượt chơi Android đang hoạt động, tắt riêng ảnh xem camera, vẫn tiếp tục nhận diện hai tay. Về màn chuẩn bị hoặc tạm dừng sẽ bật lại preview để kiểm tra tay. Thay ảnh preview một lần cho mỗi khung hình, giữ widget ảnh liên tục; giao diện game đọc gói tay mới nhất theo ticker, không dựng thêm toàn màn hình từ callback Android. Đồ họa, mô hình hai tay, luật chơi và giới hạn tín hiệu cũ 250 ms giữ nguyên.

Kiểm tra: bộ Flutter trước bài kiểm tra giao diện mới đạt 247 bài; riêng phần native tay sau bổ sung đạt 15 bài, gồm điều khiển ở nhịp 80 ms, ảnh preview không nhấp nháy qua trạng thái rỗng, vào ván tắt preview vẫn di chuyển được và mất tay thì dừng/hiện lại preview. Phân tích mã không có vấn đề. Hai bài Android đạt trên giả lập: camera YUV, nhận diện tiếp tục trong lúc preview tắt, xuống nền/mở lại, đổi camera và mô hình đóng gói. Chưa đo hiệu năng thực tế trên Realme; các con số trên là giới hạn xử lý, không phải mức tăng FPS đã đo trên điện thoại.

Chính APK release 1.0.3 đã cài/chạy trên giả lập API 37 và ghi nhận `Tracking frame ready: 480x360, revision=mobile-perf-4, camera=0` sau khi vào chế độ trải nghiệm. Nhật ký: `.cache/mobile-perf-release-logcat.log`. Giữ các quy tắc R8/JNI của bản 1.0.2. Khi thử trên Realme, so sánh cùng cảnh giữa cảm ứng và hai tay; nếu vẫn giật, gửi chẩn đoán có `Nhận diện FPS` và `Xử lý ảnh` để phân biệt tốc độ nhận diện với tốc độ vẽ game.

### Tăng tốc và tín hiệu chậm 1.0.4

Sau bản 1.0.3, người dùng báo vẫn giật và chỉ thấy tay một lúc rồi nhận thông báo đưa tay rõ vào camera. Chưa có số đo từ Realme để kết luận nguyên nhân duy nhất. Mã cũ mặc định dùng CPU; khi kết quả xử lý mất quá 250 ms, bộ lọc loại kết quả nhưng thông báo lại có thể giống trường hợp không nhìn thấy tay.

Bản 1.0.4 thử MediaPipe GPU và làm nóng mô hình trên cùng một luồng với nhận diện/đóng mô hình. Nếu khởi tạo hoặc suy luận GPU lỗi có thể bắt được, ứng dụng chuyển về CPU. Chế độ tự động/GPU/CPU được lưu trên thiết bị. Camera dùng executor riêng: chỉ tối đa một ảnh đang chờ/được nhận diện, bỏ các ảnh đến khi đang bận, trả ImageProxy cho CameraX trước khi mô hình hoàn thành. Xoay/soi gương/thu ảnh vẫn giữ tọa độ chuẩn hóa và hai tay. Mục tiêu nhịp lấy ảnh là tối đa 20 lần/giây cho GPU, 12,5 cho CPU; tốc độ thực tế phụ thuộc máy.

Khi bật điều khiển tay trên Android, game dùng ngân sách dựng khoảng 30 lần/giây để dành tài nguyên cho nhận diện; thời gian mô phỏng dùng thời gian thực tích lũy nên lượt chơi không chậm theo số lần vẽ. Đồ họa giữ nguyên. Chỉ số GPU/CPU, FPS, ms và nút sao chép đặt ngay dưới hình camera ở màn chuẩn bị/tạm dừng. Nếu kết quả quá cũ, hiển thị thông báo bị trễ thay vì chỉ yêu cầu đưa tay rõ; dữ liệu trên 250 ms vẫn không được dùng để điều khiển.

Kiểm tra: 249 bài Flutter đạt; riêng phần native/bridge/game tay đạt 16 bài sau bổ sung kiểm tra vị trí nút/chỉ số và thời gian mô phỏng ở ngân sách vẽ mới. Phân tích mã không có vấn đề. Hai bài Android đạt trên giả lập: camera và nhận diện độc lập, ngừng preview vẫn có kết quả, xuống nền/mở lại, chuyển camera và chọn CPU. Trên giả lập đồ họa phần mềm, GPU bị từ chối vì OpenGL ES dưới 3.1 và ứng dụng đã tự chạy CPU thành công. Chưa đo độ trễ hoặc khả năng tăng tốc trực tiếp trên Realme.

APK release cuối cùng 1.0.4 đã cài/chạy trên giả lập dùng GPU máy chủ với OpenGL ES 3.1. Trình dịch đồ họa của giả lập báo `GL_INVALID_ENUM` khi mô hình GPU làm nóng; mã dọn mô hình không làm gián đoạn chuyển CPU. APK tiếp tục xử lý ảnh 480 × 360 bằng CPU, ra nền/mở lại vẫn xử lý được trong cùng tiến trình, không thử lại GPU đã lỗi ở mỗi lần resume. Nhật ký `.cache/gpu-perf-release-logcat.log` có hai dòng `revision=gpu-perf-5, accelerator=cpu`. Như vậy đã xác nhận đường CPU dự phòng trong chính APK R8; **chưa xác nhận một lượt suy luận GPU thành công hay mức tăng FPS trên Realme**. Người dùng cần đọc GPU/CPU, FPS và ms ngay dưới camera của bản 1.0.4 để xác nhận.

### Hạn chờ kết quả 1.0.5

Số đo thực tế người dùng gửi từ Realme RMX3710: GPU, 7 FPS, xử lý 115 ms; kiểm tra camera ổn định nhưng vào thực hành thì có/mất tay theo chu kỳ dù giữ yên. Đã tái hiện một lỗi trong bản 1.0.4: mỗi gói mới đã tiêu tốn 115 ms của hạn tuổi ảnh 250 ms, nên chỉ còn 135 ms để chờ gói sau, trong khi khoảng cách ở 7 FPS xấp xỉ 143 ms. Bài kiểm tra một tay và hai tay cùng thất bại tại khoảng chờ 136 ms, tuổi tổng 251 ms, trước khi gói tiếp theo đến.

Sửa `HandBridge` trên Android: tách kiểm tra độ trễ lúc nhận ảnh (tối đa 250 ms) khỏi hạn im lặng của luồng kết quả (tối đa 250 ms từ lúc nhận gói gần nhất). `valid`, `ready` và từng vai tay dùng cùng cách tính mới. Gói mới quá cũ vẫn bị bộ xử lý từ chối; kết quả thực sự không thấy tay vẫn làm dừng điều khiển. Thông báo phân biệt ảnh xử lý chậm với luồng không gửi gói mới; chẩn đoán bổ sung `Chờ gói mới`. Nguồn WebSocket giữ cách kiểm tra tuổi tín hiệu cũ. Tốc độ suy luận GPU và bộ nhận diện native giữ nguyên.

Kiểm tra: tái hiện lỗi trước sửa trong `.cache/hand-cadence-before.log`; sau sửa cả một/two-hand đạt trong `.cache/hand-cadence-after.log`. Bài kiểm tra giao diện thực hành 844 × 390 gửi gói mỗi 143 ms với độ trễ 115 ms, cập nhật game mỗi 34 ms trong 6 giây: ván liên tục hoạt động khi tay đứng yên và ngừng di chuyển/bắn khi thật sự không có gói mới quá 250 ms. Toàn bộ 252 kiểm tra Flutter đạt; phân tích mã sạch; APK release 1.0.5 dựng thành công. Chưa xác nhận lại trực tiếp trên Realme sau cập nhật.

Tham khảo: [MediaPipe Hand Landmarker](https://developers.google.com/edge/mediapipe/solutions/vision/hand_landmarker), [ví dụ GPU của MediaPipe](https://github.com/google-ai-edge/mediapipe-samples/blob/main/examples/hand_landmarker/android/app/src/main/java/com/google/mediapipe/examples/handlandmarker/HandLandmarkerHelper.kt), [CameraX ImageAnalysis](https://developer.android.com/media/camera/camerax/analyze).
