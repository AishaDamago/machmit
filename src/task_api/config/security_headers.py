"""Ergänzt defensive HTTP-Header und eine Korrelations-ID (X-Request-ID) für die Fehlersuche."""

import re
import uuid

from starlette.middleware.base import BaseHTTPMiddleware, RequestResponseEndpoint
from starlette.requests import Request
from starlette.responses import Response

REQUEST_ID_HEADER = "X-Request-ID"
_VALID_REQUEST_ID = re.compile(r"[A-Za-z0-9._-]{1,64}")

# Die interaktive Doku (/docs) lädt Swagger UI von einem CDN und braucht ein Inline-Skript.
# Für diese eine Seite gilt deshalb eine lockerere Content-Security-Policy.
DOCS_PATHS = {"/docs", "/docs/oauth2-redirect"}
DOCS_CSP = (
    "default-src 'self'; script-src 'self' 'unsafe-inline' https://cdn.jsdelivr.net; "
    "style-src 'self' https://cdn.jsdelivr.net; img-src 'self' data: https://fastapi.tiangolo.com"
)

# Das Frontend unter /app/ lädt eigene Skripte und Stylesheets und ruft die API auf –
# alles von derselben Adresse ('self'), nichts von fremden Servern, kein Inline-Code.
WEB_PREFIX = "/app"
WEB_CSP = (
    "default-src 'self'; script-src 'self'; style-src 'self'; connect-src 'self'; "
    "img-src 'self' data:; frame-ancestors 'none'"
)

SECURITY_HEADERS = {
    "X-Content-Type-Options": "nosniff",
    "X-Frame-Options": "DENY",
    "Referrer-Policy": "no-referrer",
    "Content-Security-Policy": "default-src 'none'; frame-ancestors 'none'",
    "Permissions-Policy": "camera=(), microphone=(), geolocation=()",
    "Cache-Control": "no-store",
}


def sanitize_request_id(candidate: str | None) -> str:
    """Übernimmt nur harmlose IDs – alles andere würde ungeprüft im Log landen."""
    if candidate is not None and _VALID_REQUEST_ID.fullmatch(candidate):
        return candidate
    return str(uuid.uuid4())


class SecurityHeadersMiddleware(BaseHTTPMiddleware):
    async def dispatch(self, request: Request, call_next: RequestResponseEndpoint) -> Response:
        request_id = sanitize_request_id(request.headers.get(REQUEST_ID_HEADER))
        response = await call_next(request)
        response.headers[REQUEST_ID_HEADER] = request_id
        for name, value in SECURITY_HEADERS.items():
            response.headers[name] = value
        if request.url.path in DOCS_PATHS:
            response.headers["Content-Security-Policy"] = DOCS_CSP
        elif request.url.path == WEB_PREFIX or request.url.path.startswith(WEB_PREFIX + "/"):
            response.headers["Content-Security-Policy"] = WEB_CSP
        return response
