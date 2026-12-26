"""Everything around the game: start-up, health, errors, limits, logs, accounts."""
import json
import logging
from datetime import timedelta
from types import SimpleNamespace

import httpx
import pytest
from fastapi.testclient import TestClient
from postgrest.exceptions import APIError
from pydantic import ValidationError
from starlette.requests import Request
from supabase_auth.errors import AuthApiError, AuthRetryableError

import app.api.routes.auth as auth_routes
from app.core import rate_limit
from app.core.config import Settings, settings
from app.core.logging import JsonFormatter, RequestIdFilter, request_id_var
from app.main import app
from app.services import game_service, maintenance, ml_service

U = "/api/v1/game"


def broken(error):
    def fail(*args, **kwargs):
        raise error
    return fail


class TestStartup:
    def test_production_refuses_to_start_without_a_model(self, monkeypatch):
        monkeypatch.setattr(settings, "REQUIRE_MODEL", True)
        with pytest.raises(RuntimeError, match="No usable AI model"):
            with TestClient(app):
                pass

    def test_development_starts_with_the_demo_ai(self):
        with TestClient(app) as client:
            assert client.get("/health").json() == {"status": "ok"}

    def test_the_committed_model_loads_and_knows_every_prompt(self, monkeypatch):
        monkeypatch.setattr(settings, "MODEL_PATH", "models/quickdraw.onnx")
        ml_service.reset_model_cache()
        assert ml_service.model_info() == {"backend": "onnx", "classes": 60}
        assert set(game_service.PROMPTS) <= set(ml_service._labels)


class TestSettings:
    base = {"SUPABASE_URL": "https://x.supabase.co", "SUPABASE_KEY": "a", "SUPABASE_SERVICE_KEY": "b"}

    def make(self, **values):
        return Settings(_env_file=None, **self.base, **values)

    def test_the_model_is_required_in_production_unless_overridden(self, monkeypatch):
        monkeypatch.delenv("REQUIRE_MODEL")
        assert self.make(ENVIRONMENT="production").model_required is True
        assert self.make(ENVIRONMENT="development").model_required is False
        assert self.make(ENVIRONMENT="production", REQUIRE_MODEL=False).model_required is False

    @pytest.mark.parametrize(
        "bad", [{"ALLOWED_ORIGINS": "*"}, {"ENVIRONMENT": "prod"}, {"DRAWING_SECONDS": 0}, {"LOG_LEVEL": "LOUD"}]
    )
    def test_mistakes_are_caught_at_startup(self, bad):
        with pytest.raises(ValidationError):
            self.make(**bad)

    def test_origins_are_normalised(self):
        origins = self.make(ALLOWED_ORIGINS="https://a.example/, https://b.example").allowed_origins_list
        assert origins == ["https://a.example", "https://b.example"]


class TestHealth:
    def test_ready(self, client):
        body = client.get("/health/ready")
        assert body.status_code == 200
        assert body.json() == {"status": "ready", "database": "ok", "model": "mock"}

    def test_not_ready_without_a_database(self, client, db, monkeypatch):
        monkeypatch.setattr(db, "table", broken(httpx.ConnectError("down")))
        assert client.get("/health/ready").status_code == 503
        assert client.get("/health").status_code == 200  # still alive: do not restart

    def test_not_ready_without_a_required_model(self, client, monkeypatch):
        monkeypatch.setattr(settings, "REQUIRE_MODEL", True)
        assert client.get("/health/ready").status_code == 503

    def test_the_database_check_is_cached(self, client, db, monkeypatch):
        calls = []
        real = db.table
        monkeypatch.setattr(db, "table", lambda name: calls.append(name) or real(name))
        for _ in range(5):
            client.get("/health/ready")
        assert len(calls) == 1


class TestMetrics:
    def test_hidden_until_a_token_is_configured(self, client):
        assert client.get("/metrics").status_code == 404

    def test_needs_the_token_and_uses_route_templates(self, client, db, players, monkeypatch):
        monkeypatch.setattr(settings, "METRICS_TOKEN", "scrape-me")
        room = client.post(f"{U}/room/create", headers=db.headers("alice")).json()
        client.get(f"{U}/room/id/{room['game_id']}", headers=db.headers("alice"))
        assert client.get("/metrics").status_code == 401
        assert client.get("/metrics", headers={"Authorization": "Bearer wrong"}).status_code == 401
        text = client.get("/metrics", headers={"Authorization": "Bearer scrape-me"}).text
        assert "sketchduel_http_requests_total" in text
        assert "room/id/{game_id}" in text and room["game_id"] not in text


class TestResponses:
    def test_security_headers_and_request_id(self, client):
        response = client.get("/health")
        assert response.headers["x-content-type-options"] == "nosniff"
        assert response.headers["cache-control"] == "no-store"
        assert len(response.headers["x-request-id"]) == 32

    def test_a_sane_request_id_is_kept_and_a_bad_one_replaced(self, client):
        assert client.get("/health", headers={"X-Request-ID": "trace-12345"}).headers["x-request-id"] == "trace-12345"
        assert client.get("/health", headers={"X-Request-ID": "x y\t<script>"}).headers["x-request-id"] != "x y\t<script>"

    def test_a_crash_is_a_plain_500_the_browser_may_read(self, client, db, players, monkeypatch):
        monkeypatch.setattr(game_service, "create_game_room", broken(ValueError("secret detail")))
        headers = {**db.headers("alice"), "Origin": "http://localhost:5555"}
        response = client.post(f"{U}/room/create", headers=headers)
        assert response.status_code == 500 and response.json() == {"detail": "Internal server error"}
        assert response.headers["access-control-allow-origin"] == "http://localhost:5555"
        assert response.headers["x-request-id"]

    def test_foreign_origins_get_no_cors_headers(self, client):
        response = client.get("/health", headers={"Origin": "https://evil.example"})
        assert "access-control-allow-origin" not in response.headers

    def test_validation_errors_do_not_echo_the_input(self, client):
        body = {"email": "nope", "password": "hunter2-hunter2", "username": "x"}
        response = client.post("/api/v1/auth/register", json=body)
        assert response.status_code == 422 and "hunter2" not in response.text
        assert {e["loc"][-1] for e in response.json()["detail"]} == {"email", "username"}

    def test_a_body_without_a_length_cannot_get_around_the_size_cap(self, client, db, players):
        def chunks():
            for _ in range(40):
                yield b"x" * 100_000
        headers = {**db.headers("alice"), "content-type": "application/json"}
        response = client.post(f"{U}/score", content=chunks(), headers=headers)
        assert response.status_code == 413


class TestOutages:
    """Supabase being down is a 503, never a 401 (which would log the player out) or a 500."""

    @pytest.mark.parametrize(
        "error",
        [AuthRetryableError("timeout", 0), AuthApiError("oops", 502, None), httpx.ConnectError("down")],
    )
    def test_token_check(self, client, db, players, monkeypatch, error):
        monkeypatch.setattr(db.auth, "get_user", broken(error))
        assert client.post(f"{U}/room/create", headers=db.headers("alice")).status_code == 503

    @pytest.mark.parametrize(
        "error", [httpx.ReadTimeout("slow"), APIError({"message": "boom", "code": "XX000", "hint": None, "details": None})]
    )
    def test_database(self, client, db, players, monkeypatch, error):
        monkeypatch.setattr(db, "table", broken(error))
        response = client.get("/api/v1/leaderboard/top", headers=db.headers("alice"))
        assert response.status_code == 503 and "boom" not in response.text


def fake_request(headers=(), peer="10.0.0.9"):
    raw = [(k.lower().encode(), v.encode()) for k, v in headers]
    return Request({"type": "http", "headers": raw, "client": (peer, 1234)})


class TestClientIp:
    def test_headers_are_ignored_by_default(self):
        assert rate_limit.client_ip(fake_request([("X-Forwarded-For", "1.1.1.1")])) == "10.0.0.9"

    def test_counts_proxies_from_the_right(self, monkeypatch):
        monkeypatch.setattr(settings, "TRUSTED_PROXY_COUNT", 1)
        spoofed = fake_request([("X-Forwarded-For", "6.6.6.6, 203.0.113.7")])
        assert rate_limit.client_ip(spoofed) == "203.0.113.7"
        monkeypatch.setattr(settings, "TRUSTED_PROXY_COUNT", 3)  # shorter chain than configured
        assert rate_limit.client_ip(spoofed) == "10.0.0.9"

    def test_dedicated_header(self, monkeypatch):
        monkeypatch.setattr(settings, "CLIENT_IP_HEADER", "CF-Connecting-IP")
        assert rate_limit.client_ip(fake_request([("CF-Connecting-IP", "203.0.113.7")])) == "203.0.113.7"
        assert rate_limit.client_ip(fake_request()) == "10.0.0.9"


class TestLogging:
    def test_json_lines_carry_the_request_id(self):
        token = request_id_var.set("req-1")
        try:
            record = logging.LogRecord("x", logging.INFO, __file__, 1, "hi %s", ("there",), None)
            record.status = 200
            RequestIdFilter().filter(record)
        finally:
            request_id_var.reset(token)
        line = json.loads(JsonFormatter().format(record))
        assert (line["message"], line["request_id"], line["status"], line["level"]) == ("hi there", "req-1", 200, "INFO")


class TestMaintenance:
    def test_finishes_orphans_and_deletes_abandoned_rooms(self, db, players):
        created = game_service.create_game_room(players["alice"])
        game_service.join_game_room(players["bob"], created["room_code"])
        db.set_started(created["game_id"], seconds_ago=300)
        old = game_service.create_game_room(players["alice"])["game_id"]
        db.room(old)["created_at"] = (db.now() - timedelta(hours=5)).isoformat()
        assert maintenance.run_once() == {"finished_rooms": 1, "deleted_rooms": 1}
        assert db.profile("bob")["total_games"] == 1


class TestAccounts:
    def sign_up(self, monkeypatch, db, result=None, error=None):
        def sign_up(_):
            if error:
                raise error
            return result
        monkeypatch.setattr(auth_routes, "new_anon_client", lambda: SimpleNamespace(auth=SimpleNamespace(sign_up=sign_up)))
        monkeypatch.setattr(auth_routes, "_username_taken", lambda name: False)

    body = {"email": "dave@example.com", "password": "long-enough", "username": "dave"}
    created = SimpleNamespace(user=SimpleNamespace(id="u-1", identities=[1]), session=None)

    def test_register(self, client, db, monkeypatch):
        self.sign_up(monkeypatch, db, self.created)
        response = client.post("/api/v1/auth/register", json=self.body)
        assert response.status_code == 200 and response.json()["email_confirmation_required"] is True
        assert db.profile("dave")["id"] == "u-1"

    @pytest.mark.parametrize("code, status", [("23505", 409), ("XX000", 503)])
    def test_a_failed_profile_rolls_the_user_back(self, client, db, monkeypatch, code, status):
        self.sign_up(monkeypatch, db, self.created)
        error = APIError({"message": "x", "code": code, "hint": None, "details": None})
        monkeypatch.setattr(db, "insert_row", broken(error))
        deleted = []
        monkeypatch.setattr(db.auth.admin, "delete_user", deleted.append)
        assert client.post("/api/v1/auth/register", json=self.body).status_code == status
        assert deleted == ["u-1"]

    def test_existing_email(self, client, db, monkeypatch):
        self.sign_up(monkeypatch, db, error=AuthApiError("User already registered", 422, "user_already_exists"))
        assert client.post("/api/v1/auth/register", json=self.body).status_code == 409

    def test_delete_account(self, client, db, players, png):
        a, b = db.headers("alice"), db.headers("bob")
        room = client.post(f"{U}/room/create", headers=a).json()
        client.post(f"{U}/room/join", json={"room_code": room["room_code"]}, headers=b)
        db._rpc_submit_score(room["game_id"], players["alice"], 80.0)
        db._rpc_submit_score(room["game_id"], players["bob"], 20.0)

        assert client.delete("/api/v1/auth/me", headers=a).status_code == 204
        assert client.get(f"{U}/history", headers=a).status_code == 401  # the cached token is gone too
        [entry] = client.get(f"{U}/history", headers=b).json()
        assert entry["result"] == "loss" and entry["opponent_username"] is None
        view = client.get(f"{U}/room/id/{room['game_id']}", headers=b).json()
        assert view["is_draw"] is False and view["winner_id"] is None

    def test_delete_account_needs_a_token(self, client):
        assert client.delete("/api/v1/auth/me").status_code == 401


class TestDrawingFormats:
    def test_only_png_is_decoded(self):
        import base64
        import io

        from PIL import Image
        buffer = io.BytesIO()
        Image.new("RGB", (50, 50), "white").save(buffer, "TIFF")
        with pytest.raises(ml_service.InvalidDrawingError):
            ml_service.preprocess_drawing(base64.b64encode(buffer.getvalue()).decode())

    def test_a_truncated_png_is_a_clean_error(self, png):
        import base64
        raw = base64.b64decode(png())
        for cut in (20, 60, len(raw) // 2):
            with pytest.raises(ml_service.InvalidDrawingError):
                ml_service.decode_image(base64.b64encode(raw[:cut]).decode())
