# Vào Sinh tồn từ Thực hành — bản 1.1.1+8

> Cập nhật **1.1.2+9**: một tay dùng nắm giữ 3 giây rồi mở cho cả Bắt đầu và Tiếp tục. Thực hành đang tạm dừng tiếp tục cùng bài, không khởi tạo lượt Sinh tồn mới. Xem [điều khiển một tay](ONE_HAND_CONTROLS.md).

- **Thực hành** là khu luyện 11 cử chỉ, không có các đợt quái tấn công. Bài đầu yêu cầu đi tới vòng sáng, bài bắn có bia quái mô phỏng. Dòng hướng dẫn giờ khớp phương thức điều khiển: một tay/hai tay không còn hiển thị WASD.
- Theo yêu cầu mới, trên màn chuẩn bị hoặc khi đang luyện, **nắm bàn tay điều khiển giữ 3 giây** để chuyển thẳng sang **Sinh tồn có quái**. Chế độ hai tay dùng **tay phải thật**, kể cả khi đổi vai tay.
- Khi nhận đủ thời gian, hệ thống tạo một lượt Sinh tồn mới, chờ mở tay (hai tay thì mở cả hai), sau đó mới chạy đồng hồ và sinh quái. Không dùng nắm tay bắt đầu làm lệnh bắn/nạp đạn. Mất tay giữa chừng thì hủy tiến độ giữ.
- Có nút **Sinh tồn có quái** riêng. Nút **Bắt đầu thực hành** vẫn mở đúng bài tập cho người muốn luyện. Một tay giữ nắm 3 giây để Bắt đầu/Tiếp tục rồi mở tay. Hai tay dùng tay phải khoảng nửa giây ở trang chủ/màn Tiếp tục, rồi mở cả hai tay.
- Lượt chuyển từ Thực hành là lượt thật: 180 giây, 5 đợt, quái xuất hiện từ giây thứ 3. Thời gian đang chờ mở tay không tính vào ván. Kết quả đi vào lịch sử của đúng tài khoản đang đăng nhập; các bài tập không ghi thành lượt Sinh tồn.
- Màn chuẩn bị có ô xem trước phố cổ nhỏ bên trái và ô thông tin/nút bắt đầu bên phải trên màn ngang. Màn dọc xếp các ô dọc để không tràn chữ. Trong ván, thu gọn bảng vị trí/tư thế, giữ bản đồ nhỏ, thông báo ở ô nhỏ bên phải; các nút nạp/băng bó/túi đồ được đặt tránh ô thông báo khi dùng tay.

Kiểm tra tại `flutter_app/test/survival_entry_test.dart`: một/hai tay, giữ thiếu thời gian, mất tay giữa chừng, từ màn chuẩn bị và từ bài tập đang chạy, chờ mở tay không mất máu/đạn/thời gian, quái thật xuất hiện, kết quả tài khoản, và bố cục 844×390, 390×844, 1280×800. Ảnh kiểm tra không dùng webcam thật.

Kết quả: **272 kiểm tra Flutter đạt**, phân tích mã không báo vấn đề. Có 9 kiểm tra mới cho lần sửa này; API/PostgreSQL dùng phần kết nối bản 1.1.0. Trong kiểm tra tài khoản, chuyển từ trang Thực hành sang ván thật tạo đúng một kết quả, rồi đọc được kết quả đó từ Lịch sử của cùng tài khoản.
