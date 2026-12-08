"""Real Flutter/API/PostgreSQL integration, leaving the user's DB untouched."""
from dataclasses import replace
import os
from pathlib import Path
import socket
import subprocess
import sys
import time
from uuid import uuid4

import httpx
import psycopg
from psycopg import sql

from .config import Config, ROOT


def main():
    original = Config.from_env()
    name = "gestureplay_flutter_test_" + uuid4().hex[:12]
    config = replace(original, database=name)
    flutter = os.getenv("FLUTTER_ROOT")
    roots = [Path(flutter)] if flutter else []
    roots += [p / "flutter" for p in Path("D:/android").glob("flutter_windows_*")]
    sdk = next((p for p in roots if (p / "bin/cache/flutter_tools.snapshot").exists()), None)
    if sdk is None:
        raise SystemExit("Set FLUTTER_ROOT to the Flutter SDK folder.")
    dart = sdk / ("bin/cache/dart-sdk/bin/dart.exe" if os.name == "nt" else "bin/cache/dart-sdk/bin/dart")
    with socket.socket() as probe:
        probe.bind(("127.0.0.1", 0))
        port = probe.getsockname()[1]
    service = None
    with psycopg.connect(**{**original.connect_args(), "dbname": "postgres"}, autocommit=True) as admin:
        admin.execute(sql.SQL("CREATE DATABASE {} TEMPLATE template0 ENCODING 'UTF8'").format(sql.Identifier(name)))
        try:
            with psycopg.connect(**config.connect_args()) as db:
                for file in ("gestureplay_postgresql.sql", "002_account_api.sql", "003_rbac_admin.sql", "004_expedition.sql"):
                    db.execute((ROOT / "database" / file).read_text(encoding="utf-8"), prepare=False)
            env = {**os.environ, "PGDATABASE": name, "PYTHONIOENCODING": "utf-8",
                   "GESTUREPLAY_TEST_API_URL": f"http://127.0.0.1:{port}"}
            with (ROOT / ".cache/account-real-api.log").open("w", encoding="utf-8") as log:
                service = subprocess.Popen([sys.executable, "-m", "backend", "serve", "--port", str(port)],
                                           cwd=ROOT, env=env, stdout=log, stderr=log,
                                           creationflags=subprocess.CREATE_NO_WINDOW if os.name == "nt" else 0)
                deadline = time.monotonic() + 15
                while time.monotonic() < deadline:
                    try:
                        if httpx.get(env["GESTUREPLAY_TEST_API_URL"] + "/api/health", timeout=1).is_success:
                            break
                    except httpx.HTTPError:
                        pass
                    if service.poll() is not None:
                        raise RuntimeError("Test account API stopped. See .cache/account-real-api.log")
                    time.sleep(.25)
                else:
                    raise RuntimeError("Test API startup timed out.")
                result = subprocess.run([str(dart), str(sdk / "bin/cache/flutter_tools.snapshot"), "test", "--no-pub",
                                         "test/account_api_integration_test.dart", "--reporter", "expanded"],
                                        cwd=ROOT / "flutter_app", env=env)
                if result.returncode:
                    raise SystemExit(result.returncode)
            print("Real Flutter/API/PostgreSQL integration: PASS")
        finally:
            if service is not None:
                service.terminate()
                try:
                    service.wait(timeout=10)
                except subprocess.TimeoutExpired:
                    service.kill()
                    service.wait()
            if name.startswith("gestureplay_flutter_test_"):
                admin.execute(sql.SQL("DROP DATABASE {} WITH (FORCE)").format(sql.Identifier(name)))


if __name__ == "__main__":
    main()
