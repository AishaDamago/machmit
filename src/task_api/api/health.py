"""Gesundheits-Endpunkte.

- ``/api/health``   – fachlicher Endpunkt für Menschen und Smoke-Tests (fragt die Datenbank).
- ``/health/live``  – Liveness-Probe: Lebt der Prozess? (ohne Datenbank!)
- ``/health/ready`` – Readiness-Probe: Kann der Pod Anfragen bedienen? (mit Datenbank)
"""

from collections.abc import Callable
from datetime import UTC, datetime
from typing import Annotated

from fastapi import APIRouter, Depends
from fastapi.responses import JSONResponse

from task_api.api.dependencies import get_database_ping

router = APIRouter(tags=["health"])

Ping = Annotated[Callable[[], None], Depends(get_database_ping)]


@router.get("/api/health")
def health(ping: Ping) -> dict[str, str]:
    ping()  # wirft eine Ausnahme, wenn die Datenbank nicht antwortet
    return {"status": "UP", "database": "UP", "timestamp": datetime.now(UTC).isoformat()}


@router.get("/health/live")
def liveness() -> dict[str, str]:
    return {"status": "UP"}


@router.get("/health/ready")
def readiness(ping: Ping) -> JSONResponse:
    try:
        ping()
    except Exception:  # noqa: BLE001 – jede Störung bedeutet "nicht bereit"
        return JSONResponse({"status": "DOWN", "database": "DOWN"}, status_code=503)
    return JSONResponse({"status": "UP", "database": "UP"})
