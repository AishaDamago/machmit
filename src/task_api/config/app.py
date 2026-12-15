"""Kompositionswurzel: Hier werden alle Teile zusammengesteckt.

Nur an dieser Stelle trifft die API auf den Datenbank-Adapter. Tests rufen
``create_app`` mit einer Attrappe statt der echten Datenbank auf.
"""

import logging
from collections.abc import Callable
from pathlib import Path

from fastapi import FastAPI
from fastapi.responses import RedirectResponse
from fastapi.staticfiles import StaticFiles

from task_api import __version__
from task_api.api import health, tasks
from task_api.api.errors import register_error_handlers
from task_api.config.security_headers import SecurityHeadersMiddleware
from task_api.config.settings import Settings
from task_api.service import TaskService

LOG_FORMAT = "%(asctime)s %(levelname)5s %(name)s: %(message)s"

# Einfaches Frontend (HTML/CSS/JavaScript) – wird von der API selbst unter /app/ ausgeliefert.
WEB_DIR = Path(__file__).resolve().parent.parent / "web"


def configure_logging(level: str = "INFO") -> None:
    logging.basicConfig(level=level, format=LOG_FORMAT, force=True)
    logging.getLogger("alembic.runtime.plugins").setLevel(logging.WARNING)  # nur Rauschen


def create_app(service: TaskService, database_ping: Callable[[], None]) -> FastAPI:
    app = FastAPI(title="Task-API", version=__version__)
    app.state.task_service = service
    app.state.database_ping = database_ping
    app.add_middleware(SecurityHeadersMiddleware)
    register_error_handlers(app)
    app.include_router(tasks.router)
    app.include_router(health.router)
    app.mount("/app", StaticFiles(directory=WEB_DIR, html=True), name="web")

    @app.get("/", include_in_schema=False)
    def start_page() -> RedirectResponse:
        return RedirectResponse("/app/")

    return app


def create_production_app(settings: Settings | None = None) -> FastAPI:
    """Echte Anwendung mit MariaDB. Wird von ``python -m task_api`` gestartet."""
    from task_api.database import (  # noqa: PLC0415 – bewusst erst hier (Kompositionswurzel)
        SqlTaskStore,
        create_db_engine,
        create_session_factory,
        ping_database,
        run_migrations,
    )

    settings = settings or Settings()
    engine = create_db_engine(
        settings.db_host,
        settings.db_port,
        settings.db_name,
        settings.db_username,
        settings.db_password.get_secret_value(),
        settings.db_pool_size,
    )
    run_migrations(engine)
    store = SqlTaskStore(create_session_factory(engine))
    return create_app(TaskService(store), lambda: ping_database(engine))
