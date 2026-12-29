"""Security headers on every response: what a browser may load, frame and pass along."""

from starlette.datastructures import MutableHeaders
from starlette.types import ASGIApp, Message, Receive, Scope, Send

# The pages load their own scripts and styles plus Google Fonts, and call only this server.
# Nothing inline: a script injected into a page would not run.
CONTENT_SECURITY_POLICY = "; ".join(
    [
        "default-src 'self'",
        "style-src 'self' https://fonts.googleapis.com",
        "font-src https://fonts.gstatic.com",
        "img-src 'self' data:",
        "object-src 'none'",
        "base-uri 'none'",
        "form-action 'self'",
        "frame-ancestors 'none'",
    ]
)

SECURITY_HEADERS = {
    "Content-Security-Policy": CONTENT_SECURITY_POLICY,
    # Trust the declared content type instead of guessing one from the bytes
    "X-Content-Type-Options": "nosniff",
    # No other site may show these pages in a frame (older browsers ignore frame-ancestors)
    "X-Frame-Options": "DENY",
    # Never tell another site which page a visitor came from
    "Referrer-Policy": "no-referrer",
    "Permissions-Policy": "camera=(), microphone=(), geolocation=()",
}


class SecurityHeaders:
    """Middleware that adds the headers above to every HTTP response.

    Plain ASGI rather than FastAPI's @app.middleware("http"): it only touches the message
    that starts a response, so streamed completions pass through chunk by chunk.
    """

    def __init__(self, app: ASGIApp):
        self.app = app

    async def __call__(self, scope: Scope, receive: Receive, send: Send) -> None:
        if scope["type"] != "http":
            await self.app(scope, receive, send)
            return

        async def send_with_headers(message: Message) -> None:
            if message["type"] == "http.response.start":
                headers = MutableHeaders(scope=message)
                for name, value in SECURITY_HEADERS.items():
                    headers.setdefault(name, value)
            await send(message)

        await self.app(scope, receive, send_with_headers)
