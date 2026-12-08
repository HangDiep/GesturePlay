from concurrent.futures import ThreadPoolExecutor
from dataclasses import replace
from datetime import datetime, timedelta, timezone
import hashlib
from uuid import uuid4

from fastapi.testclient import TestClient
import psycopg
from psycopg import sql
import pytest

from backend.app import create_app
from backend.config import Config, ROOT


@pytest.fixture(scope="module")
def config():
    original = Config.from_env()
    name = "gestureplay_api_test_" + uuid4().hex[:16]
    created = False
    # Only the randomly named database created here is ever removed.
    with psycopg.connect(**{**original.connect_args(), "dbname": "postgres"}, autocommit=True) as admin:
        admin.execute(sql.SQL("CREATE DATABASE {} TEMPLATE template0 ENCODING 'UTF8'").format(sql.Identifier(name)))
        created = True
        test_config = replace(original, database=name)
        try:
            with psycopg.connect(**test_config.connect_args()) as db:
                for file in ("gestureplay_postgresql.sql", "002_account_api.sql", "003_rbac_admin.sql", "004_expedition.sql"):
                    db.execute((ROOT / "database" / file).read_text(encoding="utf-8"), prepare=False)
            yield test_config
        finally:
            if created and name.startswith("gestureplay_api_test_"):
                admin.execute(sql.SQL("DROP DATABASE {} WITH (FORCE)").format(sql.Identifier(name)))


@pytest.fixture
def client(config):
    with TestClient(create_app(config)) as client:
        yield client


def account(client, name="Người thử"):
    email = f"test-{uuid4().hex}@example.com"
    response = client.post("/api/auth/register", json={"display_name": name, "email": email, "password": "Game1234!"})
    assert response.status_code == 201, response.text
    data = response.json()
    return data, {"Authorization": "Bearer " + data["token"]}


def result():
    start = datetime.now(timezone.utc) - timedelta(minutes=3)
    return dict(id=str(uuid4()), played_at=start.isoformat(), ended_at=(start + timedelta(seconds=180)).isoformat(),
                won=True, seconds=180., score=750, kills=6, cores=1, shots=20, hits=12, health=35.,
                difficulty="normal", controls="Hai tay", reason="", weapon="SÚNG TRƯỜNG", ammo=7, reserve=63, medkits=2)


def test_health_and_cors(client):
    assert client.get("/api/health").json()["status"] == "ok"
    allowed = client.options("/api/me", headers={"Origin": "http://127.0.0.1:8080", "Access-Control-Request-Method": "GET"})
    assert allowed.headers["access-control-allow-origin"] == "http://127.0.0.1:8080"
    denied = client.options("/api/me", headers={"Origin": "https://other.example", "Access-Control-Request-Method": "GET"})
    assert "access-control-allow-origin" not in denied.headers


def test_register_login_hash_duplicate_and_validation(client, config):
    data, headers = account(client, "Người thử O'Neil")
    email = data["player"]["email"]
    assert "password" not in str(data)
    with psycopg.connect(**config.connect_args()) as db:
        hashed = db.execute("SELECT password_hash FROM gestureplay.users WHERE id=%s", (data["player"]["id"],)).fetchone()[0]
        stored_token = db.execute("SELECT token_hash FROM gestureplay.auth_sessions WHERE user_id=%s", (data["player"]["id"],)).fetchone()[0]
    assert hashed.startswith("$argon2id$") and "Game1234!" not in hashed
    assert stored_token == hashlib.sha256(data["token"].encode()).hexdigest()
    assert client.post("/api/auth/register", json={"display_name": "Another", "email": email.upper(), "password": "Game1234!"}).status_code == 409
    assert client.post("/api/auth/login", json={"email": email.upper(), "password": "Game1234!"}).status_code == 200
    wrong = client.post("/api/auth/login", json={"email": email, "password": "Wrong123!"})
    assert wrong.status_code == 401
    bad = client.post("/api/auth/register", json={"display_name": "a", "email": "no", "password": "secret"})
    assert bad.status_code == 422 and "secret" not in bad.text
    assert client.get("/api/me", headers=headers).json()["display_name"] == "Người thử O'Neil"


def test_logout_and_expired_sessions(client, config):
    data, headers = account(client)
    assert client.post("/api/auth/logout", headers=headers).status_code == 204
    assert client.get("/api/me", headers=headers).status_code == 401
    assert client.post("/api/auth/logout", headers=headers).status_code == 204
    logged = client.post("/api/auth/login", json={"email": data["player"]["email"], "password": "Game1234!"}).json()
    token = hashlib.sha256(logged["token"].encode()).hexdigest()
    with psycopg.connect(**config.connect_args()) as db:
        db.execute("UPDATE gestureplay.auth_sessions SET created_at=now()-interval '2 days', expires_at=now()-interval '1 day' WHERE token_hash=%s", (token,))
    assert client.get("/api/me", headers={"Authorization": "Bearer " + logged["token"]}).status_code == 401
    assert client.get("/api/me").status_code == 401


def test_profile_and_settings_are_owner_scoped(client):
    a, ah = account(client)
    b, bh = account(client)
    assert client.patch("/api/me", headers=ah, json={"display_name": "Tên mới"}).json()["display_name"] == "Tên mới"
    assert client.get("/api/me", headers=bh).json()["display_name"] != "Tên mới"
    settings = client.get("/api/settings", headers=ah).json()
    settings.update(music=.45, sensitivity=1.5, difficulty="easy", control_mode="twoHands")
    assert client.put("/api/settings", headers=ah, json=settings).status_code == 200
    assert client.get("/api/settings", headers=ah).json()["music"] == .45
    assert client.get("/api/settings", headers=bh).json()["music"] == .22
    assert client.patch("/api/me", headers=ah, json={"display_name": "Other", "user_id": b["player"]["id"]}).status_code == 422
    settings["sensitivity"] = 100
    assert client.put("/api/settings", headers=ah, json=settings).status_code == 422


def test_result_retry_immutable_stats_pagination_and_isolation(client):
    a, ah = account(client)
    _, bh = account(client)
    r = result()
    path = "/api/results/" + r["id"]
    assert client.put(path, headers=ah, json=r).status_code == 200
    assert client.put(path, headers=ah, json=r).status_code == 200
    assert client.get("/api/stats", headers=ah).json()["total"]["completed"] == 1
    assert client.put(path, headers=ah, json={**r, "score": 751}).status_code == 409
    assert client.get(path, headers=bh).status_code == 404
    assert client.get("/api/results", headers=bh).json()["items"] == []
    assert client.put(path, headers=ah, json={**r, "user_id": str(uuid4())}).status_code == 422
    assert client.put(path, headers=ah, json={**r, "hits": 100}).status_code == 422
    assert client.put("/api/results/" + str(uuid4()), headers=ah, json=r).status_code == 422
    for _ in range(2):
        new = result()
        assert client.put("/api/results/" + new["id"], headers=ah, json=new).status_code == 200
    first = client.get("/api/results?limit=2", headers=ah).json()
    assert len(first["items"]) == 2 and first["next_offset"] == 2
    second = client.get("/api/results?limit=2&offset=2", headers=ah).json()
    assert len(second["items"]) == 1 and second["next_offset"] is None
    assert client.get("/api/stats", headers=ah).json()["total"]["completed"] == 3


def test_concurrent_duplicate_upload_is_one_record(client):
    _, headers = account(client)
    r = result()
    def send(_):
        return client.put("/api/results/" + r["id"], headers=headers, json=r).status_code
    with ThreadPoolExecutor(max_workers=4) as executor:
        assert list(executor.map(send, range(4))) == [200] * 4
    assert client.get("/api/stats", headers=headers).json()["total"]["completed"] == 1


def test_practice_attempts_idempotent_and_separate_from_survival(client):
    _, headers = account(client)
    now = datetime.now(timezone.utc)
    attempt = dict(id=str(uuid4()), lesson_id="move", started_at=now.isoformat(), completed_at=None)
    path = "/api/practice/" + attempt["id"]
    assert client.put(path, headers=headers, json=attempt).status_code == 200
    attempt["completed_at"] = (now + timedelta(seconds=1)).isoformat()
    for _ in range(3):
        assert client.put(path, headers=headers, json=attempt).status_code == 200
    assert client.put(path, headers=headers, json={**attempt, "lesson_id": "shoot"}).status_code == 409
    row = client.get("/api/practice", headers=headers).json()[0]
    assert row["completed"] and row["attempts"] == 1
    assert client.get("/api/results", headers=headers).json()["items"] == []


def test_data_and_sessions_survive_server_restart(client, config):
    _, headers = account(client)
    r = result()
    assert client.put("/api/results/" + r["id"], headers=headers, json=r).status_code == 200
    with TestClient(create_app(config)) as restarted:
        assert restarted.get("/api/me", headers=headers).status_code == 200
        assert restarted.get("/api/results/" + r["id"], headers=headers).json()["score"] == 750


def test_inactive_account_and_rate_limit(client, config):
    data, headers = account(client)
    with psycopg.connect(**config.connect_args()) as db:
        db.execute("UPDATE gestureplay.users SET is_active=false WHERE id=%s", (data["player"]["id"],))
    assert client.get("/api/me", headers=headers).status_code == 401
    body = {"email": data["player"]["email"], "password": "Game1234!"}
    assert client.post("/api/auth/login", json=body).status_code in (401, 403)
    for _ in range(13):
        last = client.post("/api/auth/login", json=body)
    assert last.status_code == 429 and "Retry-After" in last.headers


def test_rbac_and_admin_endpoints(client, config):
    user_data, user_headers = account(client, "Người chơi thường")
    user_id = user_data["player"]["id"]
    assert user_data["player"]["role"] == "user"

    # Regular user is forbidden from admin endpoints
    assert client.get("/api/admin/stats", headers=user_headers).status_code == 403
    assert client.get("/api/admin/users", headers=user_headers).status_code == 403
    assert client.get("/api/admin/results", headers=user_headers).status_code == 403
    assert client.get("/api/admin/practice", headers=user_headers).status_code == 403

    # Create admin user
    admin_data, admin_headers = account(client, "Quản trị viên")
    admin_id = admin_data["player"]["id"]
    with psycopg.connect(**config.connect_args()) as db:
        db.execute("UPDATE gestureplay.users SET role='admin' WHERE id=%s", (admin_id,))

    # Admin access stats
    stats = client.get("/api/admin/stats", headers=admin_headers).json()
    assert stats["total_users"] >= 2
    assert stats["admin_users"] >= 1

    # Admin lists users and searches
    users_resp = client.get("/api/admin/users?query=Người chơi", headers=admin_headers).json()
    assert any(u["id"] == user_id for u in users_resp["items"])

    # Admin views single user details
    user_detail = client.get(f"/api/admin/users/{user_id}", headers=admin_headers).json()
    assert user_detail["user"]["id"] == user_id
    assert len(user_detail["practice"]) == 11

    # Admin cannot lock self
    bad_lock = client.patch(f"/api/admin/users/{admin_id}/status", headers=admin_headers, json={"is_active": False})
    assert bad_lock.status_code == 400

    # Admin cannot demote self
    bad_demote = client.patch(f"/api/admin/users/{admin_id}/role", headers=admin_headers, json={"role": "user"})
    assert bad_demote.status_code == 400

    # Admin locks regular user
    lock_resp = client.patch(f"/api/admin/users/{user_id}/status", headers=admin_headers, json={"is_active": False})
    assert lock_resp.status_code == 200
    assert lock_resp.json()["is_active"] is False

    # Locked user's active session is rejected
    assert client.get("/api/me", headers=user_headers).status_code == 401
    # Locked user cannot login
    assert client.post("/api/auth/login", json={"email": user_data["player"]["email"], "password": "Game1234!"}).status_code == 403

    # Admin unlocks user
    unlock_resp = client.patch(f"/api/admin/users/{user_id}/status", headers=admin_headers, json={"is_active": True})
    assert unlock_resp.status_code == 200
    assert unlock_resp.json()["is_active"] is True

    # Admin promotes user to admin
    role_resp = client.patch(f"/api/admin/users/{user_id}/role", headers=admin_headers, json={"role": "admin"})
    assert role_resp.status_code == 200
    assert role_resp.json()["role"] == "admin"

    # Save a game result as regular user and query via admin
    user_login = client.post("/api/auth/login", json={"email": user_data["player"]["email"], "password": "Game1234!"}).json()
    new_user_headers = {"Authorization": "Bearer " + user_login["token"]}
    r = result()
    client.put("/api/results/" + r["id"], headers=new_user_headers, json=r)

    # Admin queries results
    results_resp = client.get("/api/admin/results", headers=admin_headers).json()
    assert any(item["id"] == r["id"] for item in results_resp["items"])

    # Admin views single result
    detail_resp = client.get(f"/api/admin/results/{r['id']}", headers=admin_headers).json()
    assert detail_resp["id"] == r["id"]
    assert detail_resp["score"] == 750

    # Admin queries practice stats
    practice_resp = client.get("/api/admin/practice", headers=admin_headers).json()
    assert len(practice_resp["lessons"]) == 11



def test_expedition_roundtrip_retry_and_settings_compatibility(client, config):
    _, headers = account(client)
    _, other = account(client)
    settings = client.get('/api/settings', headers=headers).json()
    settings['in_game_camera'] = False
    assert client.put('/api/settings', headers=headers, json=settings).status_code == 200
    legacy = dict(settings)
    legacy.pop('in_game_camera')
    legacy['music'] = .31
    assert client.put('/api/settings', headers=headers, json=legacy).status_code == 200
    assert client.get('/api/settings', headers=headers).json()['in_game_camera'] is False
    assert client.get('/api/settings', headers=other).json()['in_game_camera'] is True
    payload = result()
    payload['expedition'] = dict(mission='signal', collected=3, extracted=True,
                                 posture='active', boss_kills=1, medkits_used=0, dodges=4)
    url = '/api/results/' + payload['id']
    assert client.put(url, headers=headers, json=payload).status_code == 200
    assert client.put(url, headers=headers, json=payload).status_code == 200
    assert client.get(url, headers=headers).json()['expedition'] == payload['expedition']
    assert client.get('/api/results', headers=headers).json()['items'][0]['expedition'] == payload['expedition']
    assert client.get(url, headers=other).status_code == 404
    changed = {**payload, 'expedition': {**payload['expedition'], 'dodges': 5}}
    assert client.put(url, headers=headers, json=changed).status_code == 409
    invalid = {**payload, 'expedition': {**payload['expedition'], 'collected': 0}}
    assert client.put(url, headers=headers, json=invalid).status_code == 422
    # The additive migration can run twice without altering existing records.
    with psycopg.connect(**config.connect_args()) as db:
        for _ in range(2):
            db.execute((ROOT / 'database/004_expedition.sql').read_text(encoding='utf-8'), prepare=False)
    assert client.get(url, headers=headers).json()['expedition'] == payload['expedition']
