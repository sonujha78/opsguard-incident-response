import json
import logging
import os
import time
from contextlib import asynccontextmanager

import redis
from fastapi import FastAPI, HTTPException
from prometheus_client import Counter, Histogram, make_asgi_app
from psycopg_pool import ConnectionPool
from pydantic import BaseModel, Field

logging.basicConfig(level=logging.INFO, format="%(asctime)s %(levelname)s %(message)s")
log = logging.getLogger("orders")

pool = ConnectionPool(os.environ["DATABASE_URL"], min_size=1, max_size=10, timeout=5,
                      check=ConnectionPool.check_connection, open=False)
cache = redis.Redis.from_url(os.environ["REDIS_URL"], socket_timeout=1, decode_responses=True)


@asynccontextmanager
async def lifespan(app):
    pool.open(wait=True)
    with pool.connection() as conn:
        conn.execute("SELECT pg_advisory_xact_lock(1)")
        conn.execute("CREATE TABLE IF NOT EXISTS orders "
                     "(id SERIAL PRIMARY KEY, item TEXT NOT NULL, quantity INT NOT NULL)")
    yield
    pool.close()


app = FastAPI(title="OpsGuard Orders API", lifespan=lifespan)
app.mount("/metrics", make_asgi_app())

REQUESTS = Counter("http_requests_total", "HTTP requests", ["method", "path", "status"])
LATENCY = Histogram("http_request_duration_seconds", "Request latency", ["path"])


@app.middleware("http")
async def record_metrics(request, call_next):
    start = time.perf_counter()
    status = 500
    try:
        response = await call_next(request)
        status = response.status_code
        return response
    finally:
        route = request.scope.get("route")
        path = route.path if route else "unmatched"
        REQUESTS.labels(request.method, path, str(status)).inc()
        LATENCY.labels(path).observe(time.perf_counter() - start)


class Order(BaseModel):
    item: str = Field(min_length=1, max_length=100)
    quantity: int = Field(gt=0, le=1000)


@app.get("/health")
def health():
    return {"status": "ok", "version": os.getenv("APP_VERSION", "dev")}


@app.get("/ready")
def ready():
    try:
        with pool.connection(timeout=2) as conn:
            conn.execute("SELECT 1")
        cache.ping()
    except Exception:
        log.exception("readiness check failed")
        raise HTTPException(503, "dependency unavailable")
    return {"status": "ready"}


@app.post("/orders", status_code=201)
def create_order(order: Order):
    with pool.connection() as conn:
        row = conn.execute("INSERT INTO orders (item, quantity) VALUES (%s, %s) RETURNING id",
                           (order.item, order.quantity)).fetchone()
    try:
        cache.delete("orders")
    except redis.RedisError:
        log.warning("cache invalidation failed")
    return {"id": row[0], **order.model_dump()}


@app.get("/orders")
def list_orders():
    try:
        if cached := cache.get("orders"):
            return json.loads(cached)
    except redis.RedisError:
        log.warning("cache read failed")
    with pool.connection() as conn:
        rows = conn.execute("SELECT id, item, quantity FROM orders ORDER BY id DESC LIMIT 50").fetchall()
    result = [{"id": r[0], "item": r[1], "quantity": r[2]} for r in rows]
    try:
        cache.setex("orders", 30, json.dumps(result))
    except redis.RedisError:
        log.warning("cache write failed")
    return result


if os.getenv("OTEL_EXPORTER_OTLP_ENDPOINT"):
    from opentelemetry import trace
    from opentelemetry.exporter.otlp.proto.http.trace_exporter import OTLPSpanExporter
    from opentelemetry.instrumentation.fastapi import FastAPIInstrumentor
    from opentelemetry.instrumentation.psycopg import PsycopgInstrumentor
    from opentelemetry.instrumentation.redis import RedisInstrumentor
    from opentelemetry.sdk.trace import TracerProvider
    from opentelemetry.sdk.trace.export import BatchSpanProcessor

    provider = TracerProvider()
    provider.add_span_processor(BatchSpanProcessor(OTLPSpanExporter()))
    trace.set_tracer_provider(provider)
    FastAPIInstrumentor.instrument_app(app, excluded_urls="health,metrics")
    PsycopgInstrumentor().instrument()
    RedisInstrumentor().instrument()
