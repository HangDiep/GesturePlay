from dataclasses import dataclass
from pathlib import Path
import os

from dotenv import load_dotenv

ROOT = Path(__file__).resolve().parents[1]


@dataclass(frozen=True)
class Config:
    host: str
    port: int
    database: str
    user: str
    password: str
    sslmode: str = "prefer"
    session_days: int = 30
    origins: tuple[str, ...] = ("http://127.0.0.1:8080", "http://localhost:8080")

    @classmethod
    def from_env(cls):
        load_dotenv(ROOT / ".env", override=False)
        return cls(
            host=os.getenv("PGHOST", "127.0.0.1"),
            port=int(os.getenv("PGPORT", "5432")),
            database=os.getenv("PGDATABASE", "gestureplay"),
            user=os.getenv("PGUSER", "postgres"),
            password=os.getenv("PGPASSWORD", ""),
            sslmode=os.getenv("PGSSLMODE", "prefer"),
            session_days=max(1, min(90, int(os.getenv("API_SESSION_DAYS", "30")))),
            origins=tuple(s.strip() for s in os.getenv(
                "API_CORS_ORIGINS", "http://127.0.0.1:8080,http://localhost:8080"
            ).split(",") if s.strip()),
        )

    def connect_args(self):
        # Never print this mapping or include it in an exception response.
        return dict(host=self.host, port=self.port, dbname=self.database,
                    user=self.user, password=self.password, sslmode=self.sslmode,
                    connect_timeout=5, application_name="gestureplay-api",
                    options="-c statement_timeout=10000 -c timezone=UTC")
