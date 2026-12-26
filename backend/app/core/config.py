from functools import lru_cache
from pathlib import Path
from typing import List, Literal, Optional

from pydantic import Field, model_validator
from pydantic_settings import BaseSettings, SettingsConfigDict

BACKEND_DIR = Path(__file__).resolve().parents[2]


class Settings(BaseSettings):
    """Application settings, loaded from environment variables or backend/.env."""

    model_config = SettingsConfigDict(
        env_file=BACKEND_DIR / ".env",
        env_file_encoding="utf-8",
        env_ignore_empty=True,
        extra="ignore",
    )

    # Supabase
    SUPABASE_URL: str
    SUPABASE_KEY: str
    SUPABASE_SERVICE_KEY: str
    SUPABASE_TIMEOUT_SECONDS: float = Field(10.0, gt=0)

    ENVIRONMENT: Literal["development", "production"] = "development"

    # CORS: comma-separated list of origins, e.g. "https://sketchduel.vercel.app"
    ALLOWED_ORIGINS: str = ""

    # ML model (ONNX). Relative paths are resolved against the backend folder.
    MODEL_PATH: str = "models/quickdraw.onnx"
    # Refuse to start without a real model. Defaults to on in production, off in development.
    REQUIRE_MODEL: Optional[bool] = None

    # Gameplay rules (enforced on the server)
    DRAWING_SECONDS: int = Field(60, ge=5, le=600)
    SUBMIT_GRACE_SECONDS: int = Field(5, ge=0, le=60)

    # Abuse protection
    MAX_DRAWING_BYTES: int = Field(2_000_000, ge=10_000)
    RATE_LIMIT_PER_MINUTE: int = Field(30, ge=1)

    # Where the client's address comes from when the API runs behind a proxy. By default no header
    # is trusted, because anybody can send one. See client_ip() in app/core/rate_limit.py.
    CLIENT_IP_HEADER: str = ""
    TRUSTED_PROXY_COUNT: int = Field(0, ge=0, le=10)

    # Housekeeping: finish orphaned matches, delete rooms nobody joined. 0 switches it off.
    MAINTENANCE_INTERVAL_SECONDS: int = Field(60, ge=0)
    WAITING_ROOM_TTL_MINUTES: int = Field(120, ge=5)

    # Observability
    LOG_LEVEL: Literal["DEBUG", "INFO", "WARNING", "ERROR"] = "INFO"
    # GET /metrics needs "Authorization: Bearer <this>". Empty: the endpoint does not exist.
    METRICS_TOKEN: str = ""

    @model_validator(mode="after")
    def refuse_wildcard_cors(self):
        if "*" in self.allowed_origins_list:
            raise ValueError("ALLOWED_ORIGINS must list exact origins; '*' is not allowed")
        return self

    @property
    def is_production(self) -> bool:
        return self.ENVIRONMENT == "production"

    @property
    def model_required(self) -> bool:
        return self.is_production if self.REQUIRE_MODEL is None else self.REQUIRE_MODEL

    @property
    def allowed_origins_list(self) -> List[str]:
        return [o.strip().rstrip("/") for o in self.ALLOWED_ORIGINS.split(",") if o.strip()]

    @property
    def model_file(self) -> Path:
        path = Path(self.MODEL_PATH)
        return path if path.is_absolute() else BACKEND_DIR / path


@lru_cache()
def get_settings() -> Settings:
    return Settings()


settings = get_settings()
