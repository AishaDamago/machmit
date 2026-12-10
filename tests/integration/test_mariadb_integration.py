"""Integrationstests: echte App, echte MariaDB, echte Migrationen."""

import pytest
from fastapi.testclient import TestClient
from sqlalchemy import inspect, text

from task_api.config.app import create_production_app
from task_api.config.settings import Settings
from task_api.database import create_db_engine, run_migrations
from tests.integration.conftest import DbParams

pytestmark = pytest.mark.integration


@pytest.fixture(scope="module")
def engine(db_params: DbParams):
    engine = create_db_engine(
        db_params.host, db_params.port, db_params.name, db_params.username, db_params.password
    )
    with engine.begin() as connection:  # sauberer Ausgangszustand
        connection.execute(text("DROP TABLE IF EXISTS tasks, alembic_version"))
    yield engine
    engine.dispose()


@pytest.fixture(scope="module")
def client(engine, db_params: DbParams) -> TestClient:
    settings = Settings(
        db_host=db_params.host,
        db_port=db_params.port,
        db_name=db_params.name,
        db_username=db_params.username,
        db_password=db_params.password,
    )
    return TestClient(create_production_app(settings), raise_server_exceptions=False)


def test_migration_creates_table(client: TestClient, engine) -> None:
    columns = {c["name"] for c in inspect(engine).get_columns("tasks")}

    assert {"id", "title", "priority", "due_date", "completed", "created_at"} <= columns


def test_migration_twice_changes_nothing(client: TestClient, engine) -> None:
    run_migrations(engine)  # zweiter Lauf: nichts mehr zu tun

    with engine.connect() as connection:
        version = connection.execute(text("SELECT version_num FROM alembic_version")).scalar_one()
    assert version == "0001"


def test_task_roundtrip_through_mariadb(client: TestClient) -> None:
    created = client.post(
        "/api/tasks",
        json={"title": "  MariaDB  ", "priority": "HIGH", "dueDate": "2030-12-31"},
    )
    assert created.status_code == 201
    task_id = created.json()["id"]

    loaded = client.get(f"/api/tasks/{task_id}").json()
    done = client.patch(f"/api/tasks/{task_id}/completion", json={"completed": True}).json()

    assert loaded["title"] == "MariaDB"
    assert loaded["dueDate"] == "2030-12-31"
    assert done["completed"] is True
    assert client.delete(f"/api/tasks/{task_id}").status_code == 204
    assert client.get(f"/api/tasks/{task_id}").status_code == 404


def test_health_reports_database(client: TestClient) -> None:
    assert client.get("/api/health").json()["database"] == "UP"
    assert client.get("/health/ready").json() == {"status": "UP", "database": "UP"}


def test_newer_database_revision_is_tolerated(client: TestClient, engine) -> None:
    # Simuliert einen Rollback: Die Datenbank ist schon auf einer neueren Revision.
    with engine.begin() as connection:
        current = connection.execute(text("SELECT version_num FROM alembic_version")).scalar_one()
        connection.execute(text("UPDATE alembic_version SET version_num = '9999'"))
    try:
        run_migrations(engine)  # darf nicht scheitern
    finally:
        with engine.begin() as connection:
            connection.execute(text("UPDATE alembic_version SET version_num = :v"), {"v": current})
