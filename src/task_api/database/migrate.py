"""Führt beim Start alle offenen Datenbank-Migrationen aus (wie Flyway in der Java-Version).

Laufen zwei Pods gleichzeitig an, darf nur einer migrieren. Dafür holt sich der Start
eine benannte Sperre in MariaDB (``GET_LOCK``); der zweite Pod wartet, bis der erste fertig ist.
"""

import logging
from pathlib import Path

from alembic import command
from alembic.config import Config
from alembic.runtime.migration import MigrationContext
from alembic.script import ScriptDirectory
from sqlalchemy import Connection, Engine, text

LOGGER = logging.getLogger(__name__)
MIGRATIONS = Path(__file__).parent / "migrations"
LOCK_NAME = "task_api_migration"
LOCK_TIMEOUT_SECONDS = 120


def alembic_config() -> Config:
    config = Config()
    config.set_main_option("script_location", str(MIGRATIONS))
    return config


def run_migrations(engine: Engine) -> None:
    with engine.connect() as connection:
        got_lock = connection.execute(
            text("SELECT GET_LOCK(:name, :timeout)"),
            {"name": LOCK_NAME, "timeout": LOCK_TIMEOUT_SECONDS},
        ).scalar_one()
        if got_lock != 1:
            raise RuntimeError("Sperre für die Migration nicht erhalten – läuft ein anderer Start?")
        try:
            config = alembic_config()
            if _database_is_newer(connection, config):
                return
            config.attributes["connection"] = connection
            command.upgrade(config, "head")
            connection.commit()
            LOGGER.info("Datenbankschema ist aktuell")
        finally:
            connection.execute(text("SELECT RELEASE_LOCK(:name)"), {"name": LOCK_NAME})


def _database_is_newer(connection: Connection, config: Config) -> bool:
    """Kennt dieser Code die Revision der Datenbank nicht, ist sie neuer (z. B. nach einem
    Rollback der Anwendung). Dann nichts tun – wie Flyway mit ``ignoreMigrationPatterns``.
    """
    current = MigrationContext.configure(connection).get_current_revision()
    known = {script.revision for script in ScriptDirectory.from_config(config).walk_revisions()}
    if current is not None and current not in known:
        LOGGER.warning(
            "Datenbank hat Revision %s, die diese Version nicht kennt – keine Migration", current
        )
        return True
    return False
