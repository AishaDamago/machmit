"""Startpunkt: ``python -m task_api`` – migriert die Datenbank und startet den Webserver."""

import uvicorn

from task_api.config.app import configure_logging, create_production_app
from task_api.config.settings import Settings


def main() -> None:
    settings = Settings()
    configure_logging(settings.log_level)
    app = create_production_app(settings)
    uvicorn.run(
        app,
        host="0.0.0.0",  # noqa: S104 – im Container muss der Server auf allen Schnittstellen lauschen
        port=settings.port,
        log_config=None,  # unser Logging-Format auch für uvicorn
        server_header=False,
        timeout_graceful_shutdown=20,
    )


if __name__ == "__main__":
    main()
