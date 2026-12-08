import argparse
import os

import psycopg

from .config import Config, ROOT


def main():
    parser = argparse.ArgumentParser(description="GesturePlay account service")
    parser.add_argument("command", choices=["init-db", "check", "serve", "set-role", "create-admin"])
    parser.add_argument("--host", default=None)
    parser.add_argument("--port", type=int, default=None)
    parser.add_argument("--email", default=None, help="Email tài khoản")
    parser.add_argument("--password", default=None, help="Mật khẩu tài khoản (tối thiểu 8 ký tự)")
    parser.add_argument("--name", default="Admin", help="Tên hiển thị tài khoản")
    parser.add_argument("--role", choices=["user", "admin"], default="admin", help="Vai trò phân quyền (mặc định: admin)")
    args = parser.parse_args()
    config = Config.from_env()
    if args.command == "serve":
        import uvicorn
        from .app import create_app
        import socket
        ips = []
        try:
            for info in socket.getaddrinfo(socket.gethostname(), None, socket.AF_INET):
                ip = info[4][0]
                if not ip.startswith("127.") and ip not in ips:
                    ips.append(ip)
        except Exception:
            pass
        host = args.host or os.getenv("API_HOST", "0.0.0.0")
        port = args.port or int(os.getenv("API_PORT", "8000"))
        print("\n" + "=" * 60)
        print(" GESTUREPLAY API SERVER DANG CHAY TREN CAC DIA CHI:")
        print(f" -> Tren Laptop:      http://localhost:{port}/api/health")
        for ip in ips:
            note = "(Mobile Hotspot)" if ip.startswith("192.168.137.") else "(Wi-Fi / LAN)"
            print(f" -> Tren Dien thoai:  http://{ip}:{port}/api/health  {note}")
        if "192.168.137.1" in ips:
            print(f"\n -> Dia chi nhap vao APK (Hotspot): http://192.168.137.1:{port}")
        elif ips:
            print(f"\n -> Dia chi nhap vao APK:           http://{ips[0]}:{port}")
        print("=" * 60 + "\n")
        uvicorn.run(create_app(config), host=host, port=port, proxy_headers=False)
        return
    try:
        with psycopg.connect(**config.connect_args()) as db:
            if args.command == "init-db":
                # Separate versioned files, no destructive migration.
                for path in ("gestureplay_postgresql.sql", "002_account_api.sql", "003_rbac_admin.sql", "004_expedition.sql"):
                    db.execute((ROOT / "database" / path).read_text(encoding="utf-8"), prepare=False)
                print("Da cap nhat cau truc GesturePlay; du lieu hien tai duoc giu nguyen.")
            elif args.command == "set-role":
                if not args.email:
                    print("Lỗi: Vui lòng cung cấp --email cần phân quyền.")
                    raise SystemExit(1)
                # Tự động cập nhật cấu trúc phân quyền (003_rbac_admin.sql) nếu cơ sở dữ liệu chưa có cột role
                db.execute((ROOT / "database" / "003_rbac_admin.sql").read_text(encoding="utf-8"), prepare=False)
                row = db.execute("UPDATE gestureplay.users SET role=%s WHERE lower(email)=%s RETURNING id, display_name, email, role",
                                 (args.role, args.email.strip().lower())).fetchone()
                if not row:
                    print(f"Lỗi: Không tìm thấy tài khoản với email '{args.email}'.")
                    print("Gợi ý: Hãy mở game trên điện thoại và Đăng ký tài khoản với email này trước, sau đó chạy lại lệnh set-role.")
                    raise SystemExit(1)
                print(f"Thành công: Đã cập nhật quyền của {row[1]} ({row[2]}) thành '{row[3]}'.")
            elif args.command == "create-admin":
                if not args.email or not args.password:
                    print("Lỗi: Cần cung cấp --email và --password (tối thiểu 8 ký tự).")
                    raise SystemExit(1)
                if len(args.password) < 8:
                    print("Lỗi: Mật khẩu phải có ít nhất 8 ký tự.")
                    raise SystemExit(1)
                db.execute((ROOT / "database" / "003_rbac_admin.sql").read_text(encoding="utf-8"), prepare=False)
                from argon2 import PasswordHasher
                pw_hash = PasswordHasher().hash(args.password)
                email = args.email.strip().lower()
                name = args.name.strip() if args.name else "Admin"
                row = db.execute("SELECT id FROM gestureplay.users WHERE lower(email)=%s", (email,)).fetchone()
                if row:
                    db.execute("UPDATE gestureplay.users SET password_hash=%s, role='admin', is_active=true WHERE id=%s", (pw_hash, row[0]))
                    print(f"Thành công: Đã cập nhật tài khoản '{email}' thành Admin với mật khẩu mới.")
                else:
                    db.execute("INSERT INTO gestureplay.users(display_name, email, password_hash, role, is_active, last_login_at) "
                               "VALUES (%s, %s, %s, 'admin', true, now())", (name, email, pw_hash))
                    print(f"Thành công: Đã tạo tài khoản Admin mới '{email}' ({name}).")
            else:
                ready = db.execute("SELECT to_regclass('gestureplay.auth_sessions'), "
                                   "to_regclass('gestureplay.practice_attempts')").fetchone()
                print("PostgreSQL: OK. Account API schema:", "OK" if all(ready) else "Chua init-db")
    except psycopg.Error as error:
        # libpq's message can contain host/user details; never dump config/DSN.
        print(f"Khong ket noi/cap nhat duoc PostgreSQL ({type(error).__name__}). Kiem tra .env va dich vu PostgreSQL.")
        raise SystemExit(1) from None


if __name__ == "__main__":
    main()
