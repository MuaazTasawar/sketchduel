import hmac
import logging
import threading
import time

from fastapi import APIRouter, Header, HTTPException, Response
from prometheus_client import CONTENT_TYPE_LATEST, generate_latest

from app.core.config import settings
from app.core.supabase import supabase_admin
from app.services import ml_service

logger = logging.getLogger(__name__)

router = APIRouter(tags=["health"])

# /health/ready is public, so its database query is cached: it cannot be used to flood Supabase.
_READY_TTL_SECONDS = 5.0
_ready_lock = threading.Lock()
_ready_cache: dict = {"at": float("-inf"), "ok": False}


def _database_ok() -> bool:
    with _ready_lock:
        if time.monotonic() - _ready_cache["at"] < _READY_TTL_SECONDS:
            return _ready_cache["ok"]
        try:
            supabase_admin.table("profiles").select("id").limit(1).execute()
            ok = True
        except Exception as error:
            logger.warning("Readiness: the database is not reachable: %s", error)
            ok = False
        _ready_cache.update(at=time.monotonic(), ok=ok)
        return ok


@router.get("/health")
async def health():
    """Liveness: the process answers. Says nothing about Supabase, so an outage there does not
    make the platform restart a healthy API."""
    return {"status": "ok"}


@router.get("/health/ready")
def ready(response: Response):
    """Readiness: can this instance serve a game right now?"""
    model = ml_service.model_info()["backend"]
    database = _database_ok()
    ok = database and (model == "onnx" or not settings.model_required)
    if not ok:
        response.status_code = 503
    return {
        "status": "ready" if ok else "unavailable",
        "database": "ok" if database else "unreachable",
        "model": model,
    }


@router.get("/metrics", include_in_schema=False)
def metrics(authorization: str = Header("")):
    expected = f"Bearer {settings.METRICS_TOKEN}"
    if not settings.METRICS_TOKEN:
        raise HTTPException(404, "Not Found")
    if not hmac.compare_digest(authorization.encode(), expected.encode()):
        raise HTTPException(401, "Not authenticated", {"WWW-Authenticate": "Bearer"})
    return Response(generate_latest(), media_type=CONTENT_TYPE_LATEST)
