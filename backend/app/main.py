import asyncio
import logging
from contextlib import asynccontextmanager

import httpx
from fastapi import FastAPI, Request
from fastapi.exceptions import RequestValidationError
from fastapi.middleware.cors import CORSMiddleware
from fastapi.responses import JSONResponse
from postgrest.exceptions import APIError

from app.api import api_router
from app.api.routes import health
from app.core.config import settings
from app.core.logging import configure_logging
from app.core.middleware import RequestMiddleware
from app.services import maintenance, ml_service

VERSION = "2.0.0"

configure_logging(settings.LOG_LEVEL, as_json=settings.is_production)
logger = logging.getLogger("sketchduel")


@asynccontextmanager
async def lifespan(_: FastAPI):
    # Load the model now, not on the first drawing of the first match.
    backend = ml_service.model_info()["backend"]
    if backend != "onnx" and settings.model_required:
        raise RuntimeError(
            f"No usable AI model at {settings.model_file}. In production the API refuses to judge "
            "matches with the random demo AI. (REQUIRE_MODEL=false overrides this.)"
        )
    logger.info("SketchDuel API %s starting (%s, AI: %s)", VERSION, settings.ENVIRONMENT, backend)

    housekeeping = None
    if settings.MAINTENANCE_INTERVAL_SECONDS:
        housekeeping = asyncio.create_task(
            maintenance.run_forever(settings.MAINTENANCE_INTERVAL_SECONDS)
        )
    yield
    if housekeeping:
        housekeeping.cancel()


app = FastAPI(
    title="SketchDuel API",
    description="Real-time AI-judged drawing battle game",
    version=VERSION,
    lifespan=lifespan,
    # The interactive docs are a development tool.
    docs_url=None if settings.is_production else "/docs",
    redoc_url=None if settings.is_production else "/redoc",
    openapi_url=None if settings.is_production else "/openapi.json",
)

# --- Middleware (the one added last runs first) -------------------------------------------------
# Drawings are uploaded as base64 PNG; refuse absurdly large bodies before parsing them.
app.add_middleware(
    RequestMiddleware,
    max_body_bytes=settings.MAX_DRAWING_BYTES + 100_000,
    hsts=settings.is_production,
)

# CORS only matters to browsers (the Android/iOS apps are unaffected). It wraps the middleware
# above so that error answers carry the CORS headers too, and the web app can read them.
# Production: set ALLOWED_ORIGINS to your deployed web origin(s).
# Development: any http://localhost:<port> / http://127.0.0.1:<port> is allowed, because
# `flutter run -d chrome` picks a random port. The API uses Bearer tokens, not cookies,
# so credentials are not allowed.
app.add_middleware(
    CORSMiddleware,
    allow_origins=settings.allowed_origins_list,
    allow_origin_regex=None
    if settings.is_production
    else r"^https?://(localhost|127\.0\.0\.1)(:\d+)?$",
    allow_credentials=False,
    allow_methods=["GET", "POST", "DELETE", "OPTIONS"],
    allow_headers=["Authorization", "Content-Type"],
    expose_headers=["X-Request-ID", "Retry-After"],
    max_age=600,
)


# --- Errors that are not the caller's fault -----------------------------------------------------
@app.exception_handler(httpx.TransportError)
@app.exception_handler(APIError)
async def supabase_unavailable(request: Request, exc: Exception):
    logger.error("Supabase request failed on %s: %s", request.url.path, exc)
    return JSONResponse({"detail": "Service temporarily unavailable, please try again"}, 503)


@app.exception_handler(RequestValidationError)
async def invalid_request(_: Request, exc: RequestValidationError):
    # Without "input": it would echo passwords and whole drawings back.
    errors = [{"type": e["type"], "loc": e["loc"], "msg": e["msg"]} for e in exc.errors()]
    return JSONResponse({"detail": errors}, 422)


app.include_router(health.router)
app.include_router(api_router, prefix="/api/v1")


@app.get("/", include_in_schema=False)
async def root():
    return {"message": "SketchDuel API is running", "version": VERSION}
