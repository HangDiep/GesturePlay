# Tài khoản và dữ liệu GesturePlay 1.1.2

## Đã nối với dữ liệu thật

- Đăng ký tên/email/mật khẩu và tự vào tài khoản sau khi đăng ký. Email không trùng dù khác chữ hoa/thường. Xác nhận mật khẩu được kiểm tra trong giao diện, không lưu xuống database.
- Đăng nhập bằng email/mật khẩu; khôi phục phiên khi mở lại. Mật khẩu dùng Argon2id. Phiên là token ngẫu nhiên 256 bit, database chỉ giữ SHA-256 của token, mặc định hết hạn sau 30 ngày. Đăng xuất có mạng thu hồi phiên hiện tại trên máy chủ.
- Xem hồ sơ, đổi tên và đọc lại trên thiết bị khác. Không lưu mật khẩu PostgreSQL hoặc mật khẩu người chơi vào APK.
- Lưu kết quả thắng/thua, độ khó, điểm, thời gian, quái, lõi, độ chính xác, máu/đạn/túi máu; lịch sử, chi tiết, lọc và thống kê theo độ khó dùng dữ liệu tài khoản thật.
- Kết quả được ghi vào hàng chờ trên thiết bị trước khi gửi. Tự gửi lại khoảng 20 giây khi ứng dụng đang mở, khi trở lại ứng dụng và khi đăng nhập lại. Có nút gửi lại/tải lại. Cùng UUID và cùng nội dung không tạo thêm dòng; cùng UUID nhưng nội dung khác bị từ chối.
- Thiết lập âm thanh, độ nhạy, đổi vai tay, giảm hiệu ứng, độ khó và kiểu điều khiển đồng bộ theo tài khoản. Lựa chọn camera/GPU và địa chỉ máy chủ thuộc từng thiết bị.
- Tiến độ 11 bài thực hành và số lần thử lưu riêng. Mỗi lần thử có UUID ổn định để gửi lại không tăng sai số lần. Thực hành không thêm điểm hoặc lượt sinh tồn.
- Phiên đăng nhập Android dùng `flutter_secure_storage`. Hàng chờ/thiết lập/lịch sử nằm trong vùng dữ liệu ứng dụng, tách theo máy chủ + tài khoản. Trình duyệt cần HTTPS hoặc localhost để dùng kho phiên.

## Chạy trên laptop hiện tại

Môi trường `.venv-api` đã được cài riêng, không thay thư viện nhận diện tay trong `.venv`. `.env` hiện tại dùng PostgreSQL database `gestureplay`.

```powershell
cd D:\GesturePlay
npm run api:check
npm run api -- --lan
```

Giữ terminal API mở. `--lan` cho phép điện thoại cùng Wi-Fi truy cập cổng 8000. Không có tùy chọn này, dịch vụ mặc định chỉ nghe trên laptop. Chỉ dịch vụ API cần kết nối PostgreSQL; điện thoại không cần mở cổng PostgreSQL.

`npm run web`, `npm run windows`, `npm run android` tự mở dịch vụ tài khoản tại cổng 8000 nếu chưa có dịch vụ tương thích. Chúng chỉ dừng API do chính lần chạy đó tạo; không dừng server người dùng mở riêng. Nếu API/database chưa sẵn sàng, vẫn chơi trải nghiệm được. Chạy `flutter run` trực tiếp thì cần mở `npm run api` ở terminal riêng trước.

## APK trên điện thoại thật

1. Cài `dist/GesturePlay-Android-Hands-1.1.2.apk` thay bản cũ. Bản 1.0.5 chưa có API tài khoản. Bản 1.1.2 giữ giao diện gọn, chuyển Thực hành sang Sinh tồn và thêm nắm tay 3 giây để tiếp tục chế độ một tay.
2. Laptop và điện thoại cùng Wi-Fi. Laptop chạy `npm run api -- --lan`, PostgreSQL đang bật. Nếu Windows hỏi quyền mạng cho Python, cho phép trên mạng riêng đang dùng.
3. Trên màn hình đăng nhập, chọn **Máy chủ tài khoản**. Điền `http://IP_WIFI_LAPTOP:8000` (ví dụ `http://192.168.1.10:8000`), chọn **Lưu và kiểm tra kết nối**.
4. Kết nối thành công thì quay về **Đăng ký**. Chơi bằng tài khoản này để lưu lâu dài; nút trải nghiệm chỉ giữ kết quả trong phiên.
5. Chơi xong, mở Lịch sử/Hồ sơ. Chờ **Đã lưu kết quả vào tài khoản**. Đóng rồi mở lại để kiểm tra phiên và dữ liệu.

Tìm IP laptop bằng `ipconfig`, lấy IPv4 trong mục Wi-Fi. Không nhập `127.0.0.1` hoặc `10.0.2.2` trên điện thoại thật. Giả lập Android dùng `http://10.0.2.2:8000`; trình duyệt trên laptop dùng `http://127.0.0.1:8000`.

Địa chỉ máy chủ lưu riêng trên từng thiết bị; muốn đổi máy chủ, đăng xuất rồi thay địa chỉ. Không đóng gói IP cố định của một mạng vào APK. Có thể đặt mặc định khi build bằng `--dart-define=GESTUREPLAY_API_URL=https://dia-chi-api-cua-ban`.

## Mất mạng và đăng xuất

Tài khoản đã đăng nhập có thể mở lại và chơi offline khi phiên trên thiết bị chưa hết hạn. Lịch sử có sẵn vẫn xem được, kết quả mới chờ gửi. Đăng ký/đăng nhập lần đầu cần kết nối API. Đồng bộ dữ liệu chạy riêng, không gọi mạng trong từng khung hình nhận diện tay.

Máy chủ báo phiên hết hạn/thu hồi thì ứng dụng đưa về đăng nhập, giữ hàng chờ của đúng tài khoản. Đăng nhập lại tài khoản đó để gửi. Đăng xuất offline xóa phiên trên thiết bị nhưng chưa thu hồi được token ở máy chủ; giao diện thông báo rõ, phiên từ xa hết hạn theo thời hạn đã cấp. Lịch sử PostgreSQL vẫn giữ nguyên.

Xóa dữ liệu/gỡ ứng dụng sẽ xóa lượt **chưa gửi** trên thiết bị. Lượt đã được máy chủ xác nhận vẫn lấy lại được khi đăng nhập cùng tài khoản. Không báo đã lưu chỉ vì đã gửi yêu cầu.

## Phân quyền User & Quản trị Admin (Bản 1.1.4)

Hệ thống phân cấp hai vai trò rõ ràng:
- **User (Người chơi thường)**: Người đăng ký mới mặc định là User. Có toàn quyền chơi game, nhận diện camera bàn tay, thực hành cử chỉ, điều chỉnh thiết lập cá nhân, đổi tên hồ sơ và xem lịch sử kết quả của chính mình.
- **Admin (Quản trị viên)**: Tài khoản có quyền Admin sẽ xuất hiện nút **Quản trị** (`menu-admin`) trên thanh điều hướng chính, mở ra bảng điều khiển quản trị toàn diện gồm 4 phân hệ:
  1. **Thống kê hệ thống**: Tổng tài khoản (hoạt động/đã khóa/admin), tổng lượt đấu, tỷ lệ sống sót thắng/thua, điểm kỷ lục Normal & Easy, tổng số quái đã tiêu diệt và thời gian sinh tồn.
  2. **Quản lý người chơi**: Danh sách tài khoản, tìm kiếm theo tên hoặc email, bộ lọc trạng thái & vai trò. Nút bấm thao tác trực tiếp:
     - **Khóa / Mở khóa tài khoản**: Khóa tức thì các tài khoản vi phạm. Tài khoản bị khóa sẽ bị hủy toàn bộ phiên làm việc ngay lập tức và bị chặn đăng nhập với thông báo rõ ràng.
     - **Cấp / Thu hồi quyền Admin**: Quản lý tài khoản nào được quyền Admin. Admin không thể tự khóa hoặc tự tước quyền của chính mình.
     - **Chi tiết người chơi**: Xem thống kê ván đấu, kỷ lục điểm và chi tiết tiến độ 11 bài thực hành của riêng người đó.
  3. **Quản lý kết quả chơi**: Xem toàn bộ lịch sử đấu của mọi người chơi; lọc linh hoạt theo tên/email, độ khó (Dễ/Bình thường), kết quả (Thắng/Thua). Nhấn vào để xem đầy đủ bảng chi tiết lượt: Điểm số, thời gian sống, số quái diệt, độ chính xác (shots/hits/accuracy%), lượng máu còn lại, trang bị vũ khí, số đạn trong băng, đạn dự trữ, túi cứu thương và lý do kết thúc.
  4. **Theo dõi thực hành**: Tổng quan tỷ lệ hoàn thành của 11 bài luyện cử chỉ (Di chuyển, Ngắm bắn, Ngồi, Nằm, Nạp đạn, Đổi súng, Băng bó, Mở cửa, Nhặt hòm, Núp bụi, Bảng kỹ năng); xem tiến độ từng người đã đạt bao nhiêu trong 11 bài và số lần luyện tập.

### Cấp quyền Admin ban đầu qua dòng lệnh CLI
Khi mới khởi tạo hệ thống, bạn có thể chỉ định tài khoản Admin đầu tiên bằng lệnh:

```powershell
.\.venv-api\Scripts\python.exe -m backend set-role --email your-email@example.com --role admin
```

Sau khi có tài khoản Admin đầu tiên, các phân quyền tiếp theo có thể thực hiện trực tiếp ngay trong giao diện trang **Quản trị** của game.

## Cài trên máy mới

```powershell
cd D:\GesturePlay
py -3.10 -m venv .venv-api
.\.venv-api\Scripts\python.exe -m pip install -r backend/requirements-lock.txt
# Sao chép .env.example thành .env, điền thông tin PostgreSQL.
# Tạo database gestureplay trong pgAdmin nếu chưa có.
npm run api:init
npm run api:check
npm run api -- --lan
```

`api:init` áp dụng `database/gestureplay_postgresql.sql`, `002_account_api.sql`, `003_rbac_admin.sql` và `004_expedition.sql`. Có thể chạy lại, không xóa tài khoản/kết quả cũ. Tổng cộng 7 bảng: 5 bảng ban đầu + `auth_sessions`, `practice_attempts`. Bản 004 bổ sung thiết lập `in_game_camera` và metadata nhiệm vụ `game_results.expedition`, lưu nguyên tử và chống trùng cùng kết quả lượt chơi. Lệnh chỉ khởi tạo cấu trúc database đã chọn, không tạo/xóa database. Khởi động lại API sau khi cập nhật mã.

`.env` chỉ backend đọc, đã loại khỏi Git/APK. `API_CORS_ORIGINS` mặc định là `http://127.0.0.1:8080,http://localhost:8080`. Chạy web ở cổng khác thì thêm đúng nguồn đó. Native Android không dùng CORS.

## Đưa lên Internet

Bản này dùng PostgreSQL và API trên laptop. Muốn truy cập ngoài Wi-Fi, triển khai `backend` và PostgreSQL trên máy chủ luôn bật, thêm HTTPS rồi nhập URL đó trong ứng dụng. Không mở trực tiếp PostgreSQL ra Internet. Client chỉ cho HTTP với IP nội bộ/localhost; địa chỉ công khai bắt buộc HTTPS.

Dịch vụ hiện tại chạy một tiến trình, có giới hạn thử đăng nhập theo IP/email, kiểm tra dữ liệu và lọc chủ tài khoản. Khi vận hành công khai, dùng role PostgreSQL riêng đủ quyền cho schema `gestureplay`, HTTPS ở reverse proxy, sao lưu và giới hạn yêu cầu dùng chung nếu chạy nhiều worker. `.env` phát triển đang dùng tài khoản PostgreSQL đã cấu hình trước.

Đợt này không bao gồm xác minh email, quên mật khẩu, đăng nhập Google hoặc bảng xếp hạng công khai. Điểm do game gửi lên; chưa có xác minh chống gian lận ở server.

## API

Các đường dẫn có tiền tố `/api`. Ngoài health/register/login, cần `Authorization: Bearer <token>`.

| Phương thức | Đường dẫn | Chức năng |
|---|---|---|
| GET | `/health` | Kiểm tra API/PostgreSQL |
| POST | `/auth/register`, `/auth/login`, `/auth/logout` | Đăng ký, đăng nhập, thu hồi phiên |
| GET/PATCH | `/me` | Hồ sơ, đổi tên |
| GET | `/results?offset=0&limit=200` | Lịch sử riêng, phân trang |
| GET/PUT | `/results/{uuid}` | Xem/lưu kết quả, chống trùng |
| GET | `/stats` | Thống kê tổng và theo độ khó |
| GET/PUT | `/settings` | Thiết lập theo tài khoản |
| GET | `/practice` | Tiến độ 11 bài |
| PUT | `/practice/{uuid}` | Lần thử, cập nhật hoàn thành |

Tài liệu tương tác tại `http://127.0.0.1:8000/docs` khi server chạy. API lấy chủ tài khoản từ token, không nhận `user_id` tùy ý từ client.

## Kiểm tra

```powershell
.\.venv-api\Scripts\python.exe -m pytest backend/tests -q
.\.venv-api\Scripts\python.exe -m backend.verify_flutter
cd flutter_app
flutter analyze
flutter test --reporter expanded
```

Hai lệnh backend tạo database thử tên ngẫu nhiên, kiểm tra bằng PostgreSQL thật rồi chỉ xóa database do chính chúng tạo. Không chèn tài khoản mẫu vào database người dùng. Lệnh thứ hai chạy Flutter gọi API thật: đăng ký/đăng nhập, hồ sơ, lưu/lấy lại kết quả, chống trùng, thu hồi phiên, tách người chơi, thiết lập và thực hành. Flutter còn kiểm tra mất mạng, khôi phục hàng chờ, phản hồi muộn và bố cục ba kích thước màn hình.

Tham khảo: [FastAPI authentication](https://fastapi.tiangolo.com/tutorial/security/oauth2-jwt/), [Psycopg parameters](https://www.psycopg.org/psycopg3/docs/basic/params.html), [Flutter Secure Storage 10.0.0](https://pub.dev/packages/flutter_secure_storage/versions/10.0.0). Backend dùng phiên ngẫu nhiên có thể thu hồi trong database thay JWT.
