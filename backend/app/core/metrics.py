"""Prometheus metrics, served at GET /metrics when METRICS_TOKEN is set."""
from prometheus_client import Counter, Histogram

HTTP_REQUESTS = Counter(
    "sketchduel_http_requests_total", "Finished HTTP requests", ["method", "route", "status"]
)
HTTP_SECONDS = Histogram(
    "sketchduel_http_request_seconds", "Time to answer a request", ["method", "route"]
)
AI_SECONDS = Histogram(
    "sketchduel_ai_seconds",
    "Time to decode and classify one drawing",
    buckets=(0.005, 0.01, 0.025, 0.05, 0.1, 0.25, 0.5, 1, 2.5),
)
DRAWINGS_SCORED = Counter("sketchduel_drawings_scored_total", "Drawings handed in", ["result"])
ROOMS_MAINTAINED = Counter(
    "sketchduel_rooms_maintained_total", "Rooms handled by the housekeeping task", ["action"]
)
