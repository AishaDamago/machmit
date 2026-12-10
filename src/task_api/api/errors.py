"""Übersetzt Ausnahmen in HTTP-Antworten im Format "Problem Details" (RFC 9457).

Jede Fehlerantwort hat den Content-Type ``application/problem+json`` und die Felder
``type``, ``title``, ``status``, ``detail`` und ``instance``.
"""

import logging

from fastapi import FastAPI, Request
from fastapi.responses import JSONResponse

from task_api.domain import TaskNotFoundError

LOGGER = logging.getLogger(__name__)
PROBLEM_JSON = "application/problem+json"


def problem(
    request: Request, status: int, kind: str, title: str, detail: str, **extra: object
) -> JSONResponse:
    body = {
        "type": f"urn:task-api:problem:{kind}",
        "title": title,
        "status": status,
        "detail": detail,
        "instance": request.url.path,
        **extra,
    }
    return JSONResponse(body, status_code=status, media_type=PROBLEM_JSON)


def register_error_handlers(app: FastAPI) -> None:
    @app.exception_handler(TaskNotFoundError)
    async def task_not_found(request: Request, error: TaskNotFoundError) -> JSONResponse:
        return problem(request, 404, "task-not-found", "Task nicht gefunden", str(error))

    @app.exception_handler(Exception)
    async def unexpected(request: Request, error: Exception) -> JSONResponse:
        LOGGER.error(
            "Unerwarteter Fehler bei %s %s", request.method, request.url.path, exc_info=error
        )
        return problem(
            request,
            500,
            "internal-error",
            "Interner Fehler",
            "Die Anfrage konnte wegen eines internen Fehlers nicht bearbeitet werden.",
        )
