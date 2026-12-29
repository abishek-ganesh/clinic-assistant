"""FastAPI entry point. Vercel's FastAPI preset finds the `app` object in this file.

Routes only: each one checks access, writes its usage row, calls one function that does the
work, fills in what it cost, and shapes the response. The work itself lives in the modules
this file imports.
"""

import json
import logging
import time
from collections.abc import AsyncIterator
from pathlib import Path

from fastapi import FastAPI, Request
from fastapi.responses import FileResponse, JSONResponse, StreamingResponse
from fastapi.staticfiles import StaticFiles

from app import db, pipeline
from app.access import (
    DENIALS,
    authorize,
    authorize_demo,
    client_ip,
    estimate_cost,
    finish_usage,
    hash_ip,
    log_usage,
    start_usage,
)
from app.booking_routes import router as booking_router
from app.config import get_settings
from app.generate import chat, chat_stream
from app.mcp_server import mcp_routes
from app.models import AccessDecision, ChatRequest, ChatResult
from app.openai_compat import (
    STREAM_DONE,
    Stream,
    UnsupportedRequest,
    completion_body,
    error_body,
    models_body,
    stream_chunk,
    translate_request,
)
from app.security_headers import SecurityHeaders
from app.stats_routes import router as stats_router
from app.thresholds import ASK_RESERVE_USD, MAX_QUESTION_CHARS
from app.token_routes import router as token_router

logger = logging.getLogger(__name__)
STATIC_DIR = Path(__file__).parent / "static"

# The demo page reports denials in its own short codes; the class endpoint uses OpenAI's.
DEMO_CODES = {
    "rate_limit_minute": "rate_limited",
    "spend_cap": "spend_cap",
    "open_spend_cap": "spend_cap",
}
UPSTREAM_MESSAGE = "A model provider failed to respond. Try again in a moment."


def docs_pages(is_production: bool) -> dict:
    """FastAPI arguments for its interactive pages: /docs, /redoc and /openapi.json.

    On while developing. Off in production, where they hand any visitor a list of every
    route and its parameters.
    """
    if is_production:
        return {"docs_url": None, "redoc_url": None, "openapi_url": None}
    return {}


app = FastAPI(title="Family Clinic Assistant", **docs_pages(get_settings().is_production))
app.add_middleware(SecurityHeaders)
app.mount("/static", StaticFiles(directory=STATIC_DIR), name="static")
app.include_router(booking_router)  # GET /book, POST /api/book
app.include_router(stats_router)  # GET /stats, GET /api/stats
app.include_router(token_router)  # GET /token, POST /api/token
# The MCP server at /mcp: plain routes, so it needs no startup hook (see app/mcp_server.py)
app.router.routes.extend(mcp_routes)


def _elapsed_ms(started: float) -> int:
    return round((time.perf_counter() - started) * 1000)


def _retry_headers(decision: AccessDecision) -> dict[str, str]:
    if decision.retry_after_seconds:
        return {"Retry-After": str(decision.retry_after_seconds)}
    return {}


def _demo_error(status: int, code: str, message: str, headers: dict | None = None) -> JSONResponse:
    return JSONResponse({"error": {"code": code, "message": message}}, status, headers=headers)


@app.get("/")
def demo_page() -> FileResponse:
    return FileResponse(STATIC_DIR / "index.html")


@app.get("/health")
def health() -> dict:
    """Reports which providers are configured, without calling them (cheap and safe to poll)."""
    settings = get_settings()
    providers = settings.providers()
    return {
        "status": "ok" if all(providers.values()) else "degraded",
        "app_env": settings.app_env,
        "providers": providers,
        "generation_model": settings.generation_model,
        "embedding_model": settings.embedding_model,
        "embedding_dimensions": settings.embedding_dimensions,
        # Token links: whether email can be sent, and the address the links will point at
        "email": bool(settings.resend_api_key and settings.email_from),
        "base_url": settings.base_url,
    }


@app.get("/health/ready")
async def health_ready() -> JSONResponse:
    """Runs one database query, so a paused or unreachable Supabase project shows up here.

    /health only reads config and says "ok" even when the database is down. The daily
    keep-alive workflow calls this route, and that query is the activity that stops a Free
    project from pausing.
    """
    started = time.perf_counter()
    no_store = {"Cache-Control": "no-store"}
    try:
        await db.ping()
    except Exception:
        logger.exception("readiness check: database query failed")
        return JSONResponse({"status": "down", "database": False}, 503, headers=no_store)
    body = {"status": "ok", "database": True, "latency_ms": _elapsed_ms(started)}
    return JSONResponse(body, headers=no_store)


@app.post("/api/ask")
async def api_ask(request: Request) -> JSONResponse:
    """The demo page's one call: a question in, every pipeline stage out."""
    started = time.perf_counter()
    try:
        question = (await request.json()).get("question")
    except (ValueError, AttributeError):
        question = None
    if not isinstance(question, str) or not 1 <= len(question.strip()) <= MAX_QUESTION_CHARS:
        return _demo_error(
            422, "invalid_question", f"Ask a question of 1 to {MAX_QUESTION_CHARS} characters."
        )
    question = question.strip()

    # If the limit check itself fails we refuse, rather than serve requests nobody is counting
    ip = client_ip(request)
    try:
        ip_hash = hash_ip(ip)
        decision = await authorize_demo(ip)
    except Exception:
        logger.exception("demo access check failed")
        return _demo_error(502, "upstream_error", UPSTREAM_MESSAGE)

    if not decision.allowed:
        denial = DENIALS[decision.reason]
        await log_usage(
            surface="demo",
            outcome="denied",
            status=denial.status,
            client_ip_hash=ip_hash,
            detail=decision.reason,
        )
        code = DEMO_CODES.get(decision.reason, decision.reason)
        return _demo_error(denial.status, code, denial.message, _retry_headers(decision))

    # The row is written before the model is called, so the next request's limit check
    # counts this one even while it is running, and even if it never finishes
    try:
        usage_id = await start_usage(
            surface="demo", reserve_usd=ASK_RESERVE_USD, client_ip_hash=ip_hash
        )
    except Exception:
        logger.exception("demo usage row could not be written")
        return _demo_error(502, "upstream_error", UPSTREAM_MESSAGE)

    try:
        result = await pipeline.ask(question)
    except Exception:
        logger.exception("pipeline failed")
        await finish_usage(usage_id, outcome="error", status=502, latency_ms=_elapsed_ms(started))
        return _demo_error(502, "upstream_error", UPSTREAM_MESSAGE)

    await finish_usage(
        usage_id,
        outcome=result.body["decision"],
        status=200,
        model=result.model,
        input_tokens=result.input_tokens,
        output_tokens=result.output_tokens,
        latency_ms=result.body["latency_ms"],
        detail=result.body["decision_reason"],
        judgments=result.body["judgments"],
    )
    return JSONResponse(result.body)


@app.get("/v1/models")
def v1_models() -> dict:
    return models_body()


def _bearer_token(request: Request) -> str | None:
    scheme, _, token = request.headers.get("authorization", "").partition(" ")
    return token.strip() if scheme.lower() == "bearer" else None


async def _finish_chat(
    usage_id: int, request: ChatRequest, result: ChatResult, started: float
) -> None:
    await finish_usage(
        usage_id,
        outcome="answered",
        status=200,
        model=result.model,
        input_tokens=result.input_tokens,
        output_tokens=result.output_tokens,
        latency_ms=_elapsed_ms(started),
        ignored_params=request.ignored_params or None,
    )


async def _sse(usage_id: int, chat_request: ChatRequest, started: float) -> AsyncIterator[str]:
    """OpenAI-format server-sent events for one streamed completion.

    If the client drops the connection the stream is cancelled here and the usage row is
    never finished, so it keeps its reserve: Anthropic bills what it had generated so far.
    """
    stream = Stream(chat_request)
    try:
        yield stream_chunk(stream)
        async for item in chat_stream(chat_request):
            if isinstance(item, ChatResult):
                # Before the final chunks, so the row is complete when the client sees [DONE]
                await _finish_chat(usage_id, chat_request, item, started)
            yield stream_chunk(stream, item)
    except Exception:
        # The 200 status line has already been sent, so the error travels as an event
        logger.exception("streamed completion failed")
        await finish_usage(usage_id, outcome="error", status=502, latency_ms=_elapsed_ms(started))
        yield f"data: {json.dumps(error_body(UPSTREAM_MESSAGE, 'api_error', 'upstream_error'))}\n\n"
        yield STREAM_DONE


@app.post("/v1/chat/completions")
async def v1_chat_completions(request: Request):
    """The class endpoint: OpenAI's chat completions shape in front of Claude."""
    started = time.perf_counter()
    try:
        decision = await authorize(_bearer_token(request))
    except Exception:
        logger.exception("token check failed")
        return JSONResponse(error_body(UPSTREAM_MESSAGE, "api_error", "upstream_error"), 502)

    if not decision.allowed:
        denial = DENIALS[decision.reason]
        await log_usage(
            surface="endpoint",
            outcome="denied",
            status=denial.status,
            token_id=decision.token_id,
            detail=decision.reason,
        )
        return JSONResponse(
            error_body(denial.message, denial.error_type, denial.code),
            denial.status,
            headers=_retry_headers(decision),
        )

    try:
        body = await request.json()
        if not isinstance(body, dict):
            raise UnsupportedRequest("The request body must be a JSON object.")
        chat_request = translate_request(body)
    except (ValueError, UnsupportedRequest) as error:
        if not isinstance(error, UnsupportedRequest):
            error = UnsupportedRequest("The request body is not valid JSON.")
        await log_usage(
            surface="endpoint",
            outcome="invalid_request",
            status=error.status,
            token_id=decision.token_id,
            detail=error.message[:200],
        )
        return JSONResponse(
            error_body(error.message, "invalid_request_error", error.code, error.param),
            error.status,
        )

    # Written before the model is called and holding the most this request can cost: the
    # prompt's size in bytes is a ceiling on its input tokens, max_tokens on its output
    reserve = estimate_cost(chat_request.model, chat_request.prompt_bytes, chat_request.max_tokens)
    try:
        usage_id = await start_usage(
            surface="endpoint", reserve_usd=reserve, token_id=decision.token_id
        )
    except Exception:
        logger.exception("endpoint usage row could not be written")
        return JSONResponse(error_body(UPSTREAM_MESSAGE, "api_error", "upstream_error"), 502)

    headers = {}
    if chat_request.ignored_params:
        headers["X-Ignored-Params"] = ", ".join(chat_request.ignored_params)

    if chat_request.stream:
        return StreamingResponse(
            _sse(usage_id, chat_request, started),
            media_type="text/event-stream",
            headers={**headers, "Cache-Control": "no-cache"},
        )

    try:
        result = await chat(chat_request)
    except Exception:
        logger.exception("completion failed")
        await finish_usage(usage_id, outcome="error", status=502, latency_ms=_elapsed_ms(started))
        return JSONResponse(error_body(UPSTREAM_MESSAGE, "api_error", "upstream_error"), 502)

    await _finish_chat(usage_id, chat_request, result, started)
    return JSONResponse(completion_body(result, chat_request), headers=headers)
