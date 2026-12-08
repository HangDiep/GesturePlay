"""Run with: .venv-api/Scripts/python.exe -m backend serve"""
from collections import defaultdict, deque
from contextlib import asynccontextmanager
from datetime import datetime, timedelta, timezone
import hashlib
import logging
import secrets
from threading import Lock
import time
from uuid import UUID

from argon2 import PasswordHasher
from argon2.exceptions import VerificationError, InvalidHashError
from fastapi import Depends, FastAPI, HTTPException, Query, Request, Response
from fastapi.exceptions import RequestValidationError
from fastapi.middleware.cors import CORSMiddleware
from fastapi.responses import JSONResponse
from fastapi.security import HTTPAuthorizationCredentials, HTTPBearer
import psycopg
from psycopg.rows import dict_row
from psycopg.types.json import Jsonb

from .config import Config
from .schemas import (Login, Register, Rename, Result, Settings, PracticeAttempt,
                      UserStatusUpdate, UserRoleUpdate)

log = logging.getLogger("gestureplay.api")
bearer = HTTPBearer(auto_error=False)
passwords = PasswordHasher()  # Argon2id, including a random salt per password.
dummy_hash = passwords.hash(secrets.token_urlsafe(24))
PROFILE = "id, display_name, email, role, is_active, created_at"
RESULT_COLUMNS = "id, played_at, ended_at, won, seconds, score, kills, cores, shots, hits, health, difficulty, controls, reason, weapon, ammo, reserve, medkits, expedition"
SETTING_COLUMNS = ", ".join(Settings.model_fields)


class LoginLimiter:
    """Bounded single-process limiter; never uses untrusted proxy headers."""
    def __init__(self):
        self.lock = Lock()
        self.hits = defaultdict(deque)

    def check(self, key, limit, window):
        now = time.monotonic()
        with self.lock:
            if len(self.hits) > 4096:
                self.hits = defaultdict(deque, {
                    k: v for k, v in self.hits.items() if v and v[-1] > now - 900
                })
                if len(self.hits) > 4096:
                    raise HTTPException(429, "Quá nhiều yêu cầu. Vui lòng thử lại sau.")
            queue = self.hits[key]
            while queue and queue[0] <= now - window:
                queue.popleft()
            if len(queue) >= limit:
                raise HTTPException(429, "Thử quá nhiều lần. Vui lòng đợi rồi thử lại.",
                                    headers={"Retry-After": str(window)})
            queue.append(now)


def create_app(config: Config | None = None):
    config = config or Config.from_env()

    def connect():
        return psycopg.connect(**config.connect_args(), row_factory=dict_row)

    @asynccontextmanager
    async def lifespan(app):
        # Migration is explicit; never silently alter an unrelated database.
        with connect() as db:
            ready = db.execute(
                "SELECT to_regclass('gestureplay.auth_sessions') AS sessions, "
                "to_regclass('gestureplay.practice_attempts') AS practice, "
                "EXISTS (SELECT 1 FROM information_schema.columns "
                "        WHERE table_schema = 'gestureplay' AND table_name = 'users' AND column_name = 'role') AS rbac, "
                "(SELECT count(*) = 2 FROM information_schema.columns WHERE table_schema = 'gestureplay' AND "
                " ((table_name = 'player_settings' AND column_name = 'in_game_camera') OR "
                "  (table_name = 'game_results' AND column_name = 'expedition'))) AS expedition"
            ).fetchone()
            if not all(ready.values()):
                raise RuntimeError("Chạy python -m backend init-db trước khi mở API để cập nhật cơ sở dữ liệu.")
        yield

    app = FastAPI(title="GesturePlay account API", version="1.0.0", lifespan=lifespan)
    app.state.config = config
    app.state.limiter = LoginLimiter()
    app.add_middleware(CORSMiddleware, allow_origins=list(config.origins),
                       allow_credentials=False, allow_methods=["GET", "POST", "PUT", "PATCH"],
                       allow_headers=["Authorization", "Content-Type"])

    @app.middleware("http")
    async def private_responses(request, call_next):
        try:
            length = int(request.headers.get("content-length", "0") or 0)
        except ValueError:
            return JSONResponse({"detail": "Yêu cầu không hợp lệ."}, status_code=400)
        if length > 65536:
            return JSONResponse({"detail": "Yêu cầu quá lớn."}, status_code=413)
        response = await call_next(request)
        response.headers["Cache-Control"] = "no-store"
        response.headers["X-Content-Type-Options"] = "nosniff"
        return response

    @app.exception_handler(RequestValidationError)
    async def invalid_input(request, error):
        # Pydantic's default detail includes input (potentially passwords/tokens).
        fields = sorted({str(e["loc"][-1]) for e in error.errors()})
        return JSONResponse({"detail": "Thông tin không hợp lệ. Kiểm tra: " + ", ".join(fields)}, status_code=422)

    @app.exception_handler(psycopg.Error)
    async def db_error(request, error):
        log.error("Database request failed: %s", type(error).__name__)
        return JSONResponse({"detail": "Chưa truy cập được dữ liệu. Vui lòng thử lại."}, status_code=503)

    def token_hash(value):
        return hashlib.sha256(value.encode()).hexdigest()

    def credentials(value: HTTPAuthorizationCredentials | None = Depends(bearer)):
        if value is None or value.scheme.lower() != "bearer" or len(value.credentials) > 512:
            raise HTTPException(401, "Bạn cần đăng nhập.", headers={"WWW-Authenticate": "Bearer"})
        return value.credentials

    def current_user(token: str = Depends(credentials)):
        with connect() as db:
            row = db.execute(f"SELECT u.id, u.display_name, u.email, u.role, u.is_active, u.created_at FROM gestureplay.auth_sessions s "
                             "JOIN gestureplay.users u ON u.id=s.user_id "
                             "WHERE s.token_hash=%s AND s.expires_at>now() AND u.is_active",
                             (token_hash(token),)).fetchone()
        if row is None:
            raise HTTPException(401, "Phiên đăng nhập đã hết hạn hoặc tài khoản đã bị khóa. Vui lòng đăng nhập lại.",
                                headers={"WWW-Authenticate": "Bearer"})
        return row

    def require_admin(user=Depends(current_user)):
        if user.get("role") != "admin":
            raise HTTPException(403, "Bạn không có quyền quản trị viên.")
        return user

    def new_session(db, user):
        token = secrets.token_urlsafe(32)
        expiry = datetime.now(timezone.utc) + timedelta(days=config.session_days)
        db.execute("DELETE FROM gestureplay.auth_sessions WHERE expires_at<=now()")
        db.execute("INSERT INTO gestureplay.auth_sessions(token_hash,user_id,expires_at) VALUES (%s,%s,%s)",
                   (token_hash(token), user["id"], expiry))
        return {"token": token, "expires_at": expiry, "player": user}

    def limit(request, email):
        ip = request.client.host if request.client else "local"
        app.state.limiter.check(("ip", ip), 40, 60)
        app.state.limiter.check(("email", ip, email), 12, 60)

    @app.get("/api/health")
    @app.get("/health")
    @app.get("/")
    def health():
        with connect() as db:
            db.execute("SELECT 1 FROM gestureplay.auth_sessions LIMIT 1")
        return {"status": "ok", "service": "gestureplay", "schema": 2}

    @app.post("/api/auth/register", status_code=201)
    def register(payload: Register, request: Request):
        limit(request, payload.email)
        hashed = passwords.hash(payload.password)
        try:
            with connect() as db:
                user = db.execute(f"INSERT INTO gestureplay.users(display_name,email,password_hash,role,is_active,last_login_at) "
                                  f"VALUES (%s,%s,%s,'user',true,now()) RETURNING {PROFILE}",
                                  (payload.display_name, payload.email, hashed)).fetchone()
                result = new_session(db, user)
            return result
        except psycopg.errors.UniqueViolation:
            raise HTTPException(409, "Email đã được sử dụng. Hãy đăng nhập hoặc dùng email khác.") from None

    @app.post("/api/auth/login")
    def login(payload: Login, request: Request):
        limit(request, payload.email)
        with connect() as db:
            row = db.execute(f"SELECT {PROFILE},password_hash FROM gestureplay.users WHERE lower(email)=%s",
                             (payload.email,)).fetchone()
            try:
                valid = passwords.verify(row["password_hash"] if row else dummy_hash, payload.password)
            except (VerificationError, InvalidHashError):
                valid = False
            if not row or not valid:
                raise HTTPException(401, "Email hoặc mật khẩu không đúng.")
            if not row["is_active"]:
                raise HTTPException(403, "Tài khoản của bạn đã bị khóa. Vui lòng liên hệ quản trị viên.")
            if passwords.check_needs_rehash(row["password_hash"]):
                db.execute("UPDATE gestureplay.users SET password_hash=%s WHERE id=%s",
                           (passwords.hash(payload.password), row["id"]))
            db.execute("UPDATE gestureplay.users SET last_login_at=now() WHERE id=%s", (row["id"],))
            return new_session(db, {k: row[k] for k in ("id", "display_name", "email", "role", "is_active", "created_at")})

    @app.post("/api/auth/logout", status_code=204)
    def logout(token: str = Depends(credentials)):
        with connect() as db:
            db.execute("DELETE FROM gestureplay.auth_sessions WHERE token_hash=%s", (token_hash(token),))
        return Response(status_code=204)

    @app.get("/api/me")
    def me(user=Depends(current_user)):
        return user

    @app.patch("/api/me")
    def rename(payload: Rename, user=Depends(current_user)):
        with connect() as db:
            return db.execute(f"UPDATE gestureplay.users SET display_name=%s WHERE id=%s RETURNING {PROFILE}",
                              (payload.display_name, user["id"])).fetchone()

    @app.get("/api/results")
    def history(user=Depends(current_user), offset: int = Query(0, ge=0), limit: int = Query(100, ge=1, le=200)):
        with connect() as db:
            rows = db.execute(f"SELECT {RESULT_COLUMNS} FROM gestureplay.game_results WHERE user_id=%s "
                              "ORDER BY played_at DESC,id LIMIT %s OFFSET %s",
                              (user["id"], limit + 1, offset)).fetchall()
        return {"items": rows[:limit], "next_offset": offset + limit if len(rows) > limit else None}

    @app.get("/api/results/{round_id}")
    def result_detail(round_id: UUID, user=Depends(current_user)):
        with connect() as db:
            row = db.execute(f"SELECT {RESULT_COLUMNS} FROM gestureplay.game_results WHERE user_id=%s AND id=%s",
                             (user["id"], round_id)).fetchone()
        if not row:
            raise HTTPException(404, "Không tìm thấy lượt chơi.")
        return row

    @app.put("/api/results/{round_id}")
    def save_result(round_id: UUID, payload: Result, user=Depends(current_user)):
        if round_id != payload.id:
            raise HTTPException(422, "Mã lượt chơi không khớp.")
        try:
            with connect() as db:
                db.execute("SELECT gestureplay.save_game_result(%s,%s)",
                           (user["id"], Jsonb(payload.model_dump(mode="json"))))
            return {"id": round_id, "saved": True}
        except psycopg.errors.CheckViolation:
            raise HTTPException(409, "Mã lượt đã lưu với nội dung khác; không ghi đè kết quả.") from None

    @app.get("/api/stats")
    def stats(user=Depends(current_user)):
        with connect() as db:
            total = db.execute("SELECT * FROM gestureplay.personal_stats WHERE user_id=%s", (user["id"],)).fetchone()
            levels = db.execute("SELECT * FROM gestureplay.personal_stats_by_difficulty WHERE user_id=%s ORDER BY difficulty",
                                (user["id"],)).fetchall()
        return {"total": total, "by_difficulty": levels}

    @app.get("/api/settings")
    def settings(user=Depends(current_user)):
        with connect() as db:
            return db.execute(f"SELECT {SETTING_COLUMNS} FROM gestureplay.player_settings WHERE user_id=%s",
                              (user["id"],)).fetchone()

    @app.put("/api/settings")
    def save_settings(payload: Settings, user=Depends(current_user)):
        # Column names come only from the fixed Pydantic schema, never input.
        values = payload.model_dump(exclude_unset=True)
        assignment = ", ".join(f"{name}=%s" for name in values)
        with connect() as db:
            return db.execute(f"UPDATE gestureplay.player_settings SET {assignment} WHERE user_id=%s RETURNING {SETTING_COLUMNS}",
                              (*values.values(), user["id"])).fetchone()

    @app.get("/api/practice")
    def practice(user=Depends(current_user)):
        with connect() as db:
            return db.execute("SELECT l.id,l.title,coalesce(p.attempts,0) AS attempts,coalesce(p.completed,false) AS completed,"
                              "p.completed_at,p.last_practiced_at FROM gestureplay.practice_lessons l LEFT JOIN "
                              "gestureplay.practice_progress p ON p.lesson_id=l.id AND p.user_id=%s ORDER BY l.sort_order",
                              (user["id"],)).fetchall()

    @app.put("/api/practice/{attempt_id}")
    def save_practice(attempt_id: UUID, payload: PracticeAttempt, user=Depends(current_user)):
        if attempt_id != payload.id:
            raise HTTPException(422, "Mã thực hành không khớp.")
        with connect() as db:
            # Serialize each owner's lesson, so concurrent retries/devices keep
            # the aggregate exactly consistent with committed attempts.
            db.execute("SELECT id FROM gestureplay.users WHERE id=%s FOR UPDATE", (user["id"],))
            row = db.execute("INSERT INTO gestureplay.practice_attempts AS a(user_id,id,lesson_id,started_at,completed_at) "
                             "VALUES (%s,%s,%s,%s,%s) ON CONFLICT(user_id,id) DO UPDATE "
                             "SET completed_at=coalesce(a.completed_at,EXCLUDED.completed_at) "
                             "WHERE a.lesson_id=EXCLUDED.lesson_id AND a.started_at=EXCLUDED.started_at RETURNING id",
                             (user["id"], payload.id, payload.lesson_id, payload.started_at, payload.completed_at)).fetchone()
            if not row:
                raise HTTPException(409, "Mã thực hành đã được dùng cho bài khác.")
            db.execute("INSERT INTO gestureplay.practice_progress(user_id,lesson_id,attempts,completed,completed_at,last_practiced_at) "
                       "SELECT user_id,lesson_id,count(*)::integer,bool_or(completed_at IS NOT NULL),min(completed_at),"
                       "max(coalesce(completed_at,started_at)) FROM gestureplay.practice_attempts WHERE user_id=%s AND lesson_id=%s "
                       "GROUP BY user_id,lesson_id ON CONFLICT(user_id,lesson_id) DO UPDATE SET attempts=EXCLUDED.attempts,"
                       "completed=EXCLUDED.completed,completed_at=EXCLUDED.completed_at,last_practiced_at=EXCLUDED.last_practiced_at",
                       (user["id"], payload.lesson_id))
        return {"id": attempt_id, "saved": True}

    # =========================================================================
    # Admin Endpoints (RBAC)
    # =========================================================================

    @app.get("/api/admin/stats")
    def admin_stats(admin=Depends(require_admin)):
        with connect() as db:
            users_stat = db.execute("""
                SELECT
                    count(*)::integer AS total_users,
                    count(*) FILTER (WHERE is_active)::integer AS active_users,
                    count(*) FILTER (WHERE NOT is_active)::integer AS locked_users,
                    count(*) FILTER (WHERE role='admin')::integer AS admin_users
                FROM gestureplay.users
            """).fetchone()

            games_stat = db.execute("""
                SELECT
                    count(*)::integer AS total_games,
                    count(*) FILTER (WHERE won)::integer AS total_won,
                    count(*) FILTER (WHERE NOT won)::integer AS total_lost,
                    coalesce(sum(seconds), 0)::double precision AS total_seconds,
                    coalesce(sum(kills), 0)::integer AS total_kills,
                    max(score) FILTER (WHERE difficulty='easy')::integer AS best_score_easy,
                    max(score) FILTER (WHERE difficulty='normal')::integer AS best_score_normal
                FROM gestureplay.game_results
            """).fetchone()

            total_games = games_stat["total_games"] or 0
            total_won = games_stat["total_won"] or 0
            win_rate = round((total_won / total_games * 100), 1) if total_games > 0 else 0.0

            return {
                **users_stat,
                **games_stat,
                "win_rate": win_rate,
            }

    @app.get("/api/admin/users")
    def admin_users(admin=Depends(require_admin),
                    query: str | None = Query(None),
                    role: str | None = Query(None),
                    is_active: bool | None = Query(None),
                    offset: int = Query(0, ge=0),
                    limit: int = Query(50, ge=1, le=200)):
        where_clauses = ["1=1"]
        params = []
        if query:
            q = f"%{query.strip().lower()}%"
            where_clauses.append("(lower(u.display_name) LIKE %s OR lower(u.email) LIKE %s)")
            params.extend([q, q])
        if role in ("user", "admin"):
            where_clauses.append("u.role = %s")
            params.append(role)
        if is_active is not None:
            where_clauses.append("u.is_active = %s")
            params.append(is_active)

        where_sql = " AND ".join(where_clauses)
        with connect() as db:
            total = db.execute(f"SELECT count(*)::integer FROM gestureplay.users u WHERE {where_sql}", params).fetchone()["count"]
            sql_users = f"""
                SELECT
                    u.id, u.display_name, u.email, u.role, u.is_active, u.created_at, u.last_login_at,
                    coalesce(count(DISTINCT r.id), 0)::integer AS total_games,
                    coalesce(count(DISTINCT r.id) FILTER (WHERE r.won), 0)::integer AS won_games,
                    coalesce(count(DISTINCT p.lesson_id) FILTER (WHERE p.completed), 0)::integer AS practice_completed
                FROM gestureplay.users u
                LEFT JOIN gestureplay.game_results r ON r.user_id = u.id
                LEFT JOIN gestureplay.practice_progress p ON p.user_id = u.id
                WHERE {where_sql}
                GROUP BY u.id
                ORDER BY u.created_at DESC
                LIMIT %s OFFSET %s
            """
            rows = db.execute(sql_users, (*params, limit + 1, offset)).fetchall()
        return {
            "items": rows[:limit],
            "total": total,
            "next_offset": offset + limit if len(rows) > limit else None
        }

    @app.get("/api/admin/users/{user_id}")
    def admin_user_detail(user_id: UUID, admin=Depends(require_admin)):
        with connect() as db:
            user = db.execute(f"SELECT {PROFILE}, last_login_at FROM gestureplay.users WHERE id=%s", (user_id,)).fetchone()
            if not user:
                raise HTTPException(404, "Không tìm thấy người chơi.")
            settings = db.execute(f"SELECT {SETTING_COLUMNS} FROM gestureplay.player_settings WHERE user_id=%s", (user_id,)).fetchone()
            practice = db.execute("""
                SELECT l.id AS lesson_id, l.title, coalesce(p.attempts, 0)::integer AS attempts,
                       coalesce(p.completed, false) AS completed, p.completed_at, p.last_practiced_at
                FROM gestureplay.practice_lessons l
                LEFT JOIN gestureplay.practice_progress p ON p.lesson_id = l.id AND p.user_id = %s
                ORDER BY l.sort_order
            """, (user_id,)).fetchall()
            summary = db.execute("""
                SELECT
                    count(*)::integer AS total_games,
                    count(*) FILTER (WHERE won)::integer AS won_games,
                    coalesce(max(score), 0)::integer AS best_score,
                    coalesce(sum(seconds), 0)::double precision AS total_seconds,
                    coalesce(sum(kills), 0)::integer AS total_kills
                FROM gestureplay.game_results WHERE user_id=%s
            """, (user_id,)).fetchone()
            recent = db.execute(f"SELECT {RESULT_COLUMNS} FROM gestureplay.game_results WHERE user_id=%s ORDER BY played_at DESC LIMIT 10", (user_id,)).fetchall()
        return {
            "user": user,
            "settings": settings,
            "practice": practice,
            "summary": summary,
            "recent_results": recent
        }

    @app.patch("/api/admin/users/{user_id}/status")
    def admin_update_status(user_id: UUID, payload: UserStatusUpdate, admin=Depends(require_admin)):
        if user_id == admin["id"] and not payload.is_active:
            raise HTTPException(400, "Không thể tự khóa tài khoản của chính mình.")
        with connect() as db:
            user = db.execute(f"UPDATE gestureplay.users SET is_active=%s, updated_at=now() WHERE id=%s RETURNING {PROFILE}",
                              (payload.is_active, user_id)).fetchone()
            if not user:
                raise HTTPException(404, "Không tìm thấy người chơi.")
            if not payload.is_active:
                db.execute("DELETE FROM gestureplay.auth_sessions WHERE user_id=%s", (user_id,))
        return user

    @app.patch("/api/admin/users/{user_id}/role")
    def admin_update_role(user_id: UUID, payload: UserRoleUpdate, admin=Depends(require_admin)):
        if user_id == admin["id"] and payload.role != "admin":
            raise HTTPException(400, "Không thể tự thu hồi quyền quản trị của chính mình.")
        with connect() as db:
            user = db.execute(f"UPDATE gestureplay.users SET role=%s, updated_at=now() WHERE id=%s RETURNING {PROFILE}",
                              (payload.role, user_id)).fetchone()
            if not user:
                raise HTTPException(404, "Không tìm thấy người chơi.")
        return user

    @app.get("/api/admin/results")
    def admin_results(admin=Depends(require_admin),
                      user_id: UUID | None = Query(None),
                      query: str | None = Query(None),
                      difficulty: str | None = Query(None),
                      won: bool | None = Query(None),
                      start_date: str | None = Query(None),
                      end_date: str | None = Query(None),
                      offset: int = Query(0, ge=0),
                      limit: int = Query(50, ge=1, le=200)):
        where_clauses = ["1=1"]
        params = []
        if user_id is not None:
            where_clauses.append("r.user_id = %s")
            params.append(user_id)
        if query:
            q = f"%{query.strip().lower()}%"
            where_clauses.append("(lower(u.display_name) LIKE %s OR lower(u.email) LIKE %s)")
            params.extend([q, q])
        if difficulty in ("easy", "normal"):
            where_clauses.append("r.difficulty = %s")
            params.append(difficulty)
        if won is not None:
            where_clauses.append("r.won = %s")
            params.append(won)
        if start_date:
            where_clauses.append("r.played_at >= %s")
            params.append(start_date)
        if end_date:
            where_clauses.append("r.played_at <= %s")
            params.append(end_date)

        where_sql = " AND ".join(where_clauses)
        with connect() as db:
            total = db.execute(f"SELECT count(*)::integer FROM gestureplay.game_results r JOIN gestureplay.users u ON u.id = r.user_id WHERE {where_sql}", params).fetchone()["count"]
            sql_results = f"""
                SELECT
                    r.id, r.user_id, u.display_name, u.email,
                    r.played_at, r.ended_at, r.won, r.seconds, r.score, r.kills, r.cores,
                    r.shots, r.hits, r.accuracy, r.health, r.difficulty, r.controls,
                    r.reason, r.weapon, r.ammo, r.reserve, r.medkits
                FROM gestureplay.game_results r
                JOIN gestureplay.users u ON u.id = r.user_id
                WHERE {where_sql}
                ORDER BY r.played_at DESC, r.id
                LIMIT %s OFFSET %s
            """
            rows = db.execute(sql_results, (*params, limit + 1, offset)).fetchall()
        return {
            "items": rows[:limit],
            "total": total,
            "next_offset": offset + limit if len(rows) > limit else None
        }

    @app.get("/api/admin/results/{round_id}")
    def admin_result_detail(round_id: UUID, admin=Depends(require_admin)):
        with connect() as db:
            row = db.execute(f"""
                SELECT
                    r.id, r.user_id, u.display_name, u.email,
                    r.played_at, r.ended_at, r.won, r.seconds, r.score, r.kills, r.cores,
                    r.shots, r.hits, r.accuracy, r.health, r.difficulty, r.controls,
                    r.reason, r.weapon, r.ammo, r.reserve, r.medkits
                FROM gestureplay.game_results r
                JOIN gestureplay.users u ON u.id = r.user_id
                WHERE r.id = %s
            """, (round_id,)).fetchone()
            if not row:
                raise HTTPException(404, "Không tìm thấy lượt chơi.")
            return row

    @app.get("/api/admin/practice")
    def admin_practice(admin=Depends(require_admin), query: str | None = Query(None)):
        with connect() as db:
            lessons = db.execute("""
                SELECT
                    l.id, l.title, l.sort_order,
                    coalesce(count(DISTINCT p.user_id) FILTER (WHERE p.completed), 0)::integer AS completed_users,
                    coalesce(sum(p.attempts), 0)::integer AS total_attempts
                FROM gestureplay.practice_lessons l
                LEFT JOIN gestureplay.practice_progress p ON p.lesson_id = l.id
                GROUP BY l.id
                ORDER BY l.sort_order
            """).fetchall()

            where_clause = ""
            params = []
            if query:
                q = f"%{query.strip().lower()}%"
                where_clause = "WHERE lower(u.display_name) LIKE %s OR lower(u.email) LIKE %s"
                params.extend([q, q])

            user_progress = db.execute(f"""
                SELECT
                    u.id, u.display_name, u.email,
                    coalesce(count(DISTINCT p.lesson_id) FILTER (WHERE p.completed), 0)::integer AS completed_lessons,
                    coalesce(sum(p.attempts), 0)::integer AS total_attempts,
                    max(p.last_practiced_at) AS last_practiced_at
                FROM gestureplay.users u
                LEFT JOIN gestureplay.practice_progress p ON p.user_id = u.id
                {where_clause}
                GROUP BY u.id
                ORDER BY completed_lessons DESC, total_attempts DESC
                LIMIT 100
            """, params).fetchall()

            return {
                "lessons": lessons,
                "users": user_progress
            }

    return app
