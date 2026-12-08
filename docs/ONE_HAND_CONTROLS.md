# Một tay: Bắt đầu và Tiếp tục bằng nắm tay — 1.1.2+9

Sau khi chọn **Bàn tay / Camera**:

1. Đưa một bàn tay mở rõ trước camera, chờ báo sẵn sàng.
2. **Nắm toàn bộ bàn tay, giữ khoảng 3 giây.** Thanh tiến độ cho biết thời gian đang giữ.
3. Khi hiện **Đã nhận bắt đầu** hoặc **Đã nhận tiếp tục**, **mở bàn tay** để ván chạy.

Cùng cử chỉ được dùng ở trang bắt đầu và màn **Tạm dừng**, không cần trỏ/chụm vào nút Tiếp tục. Một tay dùng bàn tay đang được nhận diện; không bắt buộc tay phải. Các nút cảm ứng vẫn dùng được.

Nếu mất nhận diện, game dừng đi/bắn. Đưa bàn tay mở trở lại, đợi sẵn sàng rồi nắm giữ lại 3 giây. Mất tay giữa lúc giữ thì thanh đếm trở về đầu. Nắm cũ đang giữ từ lúc tạm dừng phải mở ra trước khi nắm lại; không tự tiếp tục khi vừa tìm thấy tay.

**Tiếp tục giữ đúng ván hiện tại**: máu, đạn, thời gian và vị trí không khởi tạo lại. Trong Thực hành đang tạm dừng, cử chỉ tiếp tục đúng bài đó. Khi đang ở trang chuẩn bị Thực hành hoặc đang luyện bình thường, giữ nắm 3 giây vẫn chuyển sang Sinh tồn theo yêu cầu trước đó. Chế độ hai tay giữ thời gian xác nhận khoảng nửa giây, dùng tay phải rồi mở cả hai tay.

Trong lúc đang chơi, nắm ngắn/thả vẫn nạp đạn, nắm 0,8 giây vẫn mở bảng thao tác. Cử chỉ Bắt đầu/Tiếp tục chỉ dùng trong các màn chờ tương ứng.

## Sửa lỗi nhận diện trạng thái mở tay

Trước đây trạng thái nhả chụm (`released`) có thể vẫn bật khi bốn ngón đang gập thành nắm đấm. Chỉ kiểm tra nhả chụm đã cho ván chạy trước khi người chơi mở tay, gây lẫn với nạp đạn/bảng thao tác. Bản 1.1.2 kiểm tra bàn tay mở đầy đủ: đã nhả chụm, không chụm, không nắm và không đang xác nhận nắm.

Đã tái hiện lỗi bằng dữ liệu mốc bàn tay chạy qua chính `NativeHandProcessor`, không chỉ gói cử chỉ tạo sẵn. Kiểm tra trước sửa thất bại vì ván chuyển sang Playing trong lúc còn nắm. Sau sửa, ván giữ Paused và đợi mở tay thật sự; mở rồi vẫn giữ nguyên máu/đạn, không nạp hoặc bắn nhầm.

`flutter_app/test/one_hand_resume_test.dart` kiểm tra khởi động/tiếp tục không bấm nút ở 844×390, 390×844 và 1280×800; giữ chưa đủ 3 giây, mất tay, nắm cũ, tiếp tục cùng bài luyện và pipeline nhận diện Android. Đây là kiểm tra mô phỏng dữ liệu camera, chưa phải lượt thử trực tiếp trên Realme.

Kết quả bản 1.1.2: **278 kiểm tra Flutter đạt**, trong đó có 6 bài mới cho lần sửa này; `dart analyze lib test` không báo vấn đề. Nhật ký tái hiện trước sửa: `.cache/one-hand-resume-before.log`, `.cache/one-hand-native-before.log`; kiểm tra sau sửa: `.cache/one-hand-native-after.log`, `.cache/one-hand-all-tests.log`.
