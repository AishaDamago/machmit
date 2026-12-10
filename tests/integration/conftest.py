"""Echte MariaDB für die Integrationstests.

Zwei Wege:
1. Umgebungsvariable ``TEST_DB_HOST`` gesetzt → diese Datenbank wird benutzt
   (z. B. ``TEST_DB_HOST=127.0.0.1 TEST_DB_PASSWORD=… uv run pytest``).
2. Sonst startet Testcontainers einen Wegwerf-Container ``mariadb:11.4``.
   Fehlt Docker, werden die Tests übersprungen (Ergebnis ``s`` statt ``.``).
"""

import os
from collections.abc import Iterator
from dataclasses import dataclass

import pytest

MARIADB_IMAGE = "mariadb:11.4"


@dataclass(frozen=True)
class DbParams:
    host: str
    port: int
    name: str
    username: str
    password: str


@pytest.fixture(scope="session")
def db_params() -> Iterator[DbParams]:
    if os.environ.get("TEST_DB_HOST"):
        yield DbParams(
            host=os.environ["TEST_DB_HOST"],
            port=int(os.environ.get("TEST_DB_PORT", "3306")),
            name=os.environ.get("TEST_DB_NAME", "taskdb_test"),
            username=os.environ.get("TEST_DB_USERNAME", "taskapp"),
            password=os.environ.get("TEST_DB_PASSWORD", ""),
        )
        return
    try:
        from testcontainers.community.mysql import MySqlContainer  # noqa: PLC0415
        from testcontainers.core.docker_client import DockerClient  # noqa: PLC0415

        DockerClient().client.ping()
    except Exception as error:  # noqa: BLE001
        pytest.skip(f"Keine MariaDB: TEST_DB_HOST fehlt und Docker ist nicht erreichbar ({error})")
    with MySqlContainer(
        MARIADB_IMAGE, dialect="pymysql", username="taskapp", password="test", dbname="taskdb"
    ) as container:
        yield DbParams(
            host=container.get_container_host_ip(),
            port=int(container.get_exposed_port(3306)),
            name="taskdb",
            username="taskapp",
            password="test",
        )
