"""Gemeinsame Test-Helfer (pytest findet diese Datei automatisch)."""

from datetime import UTC, datetime

import pytest
from fastapi.testclient import TestClient

from task_api.config.app import create_app
from task_api.service import TaskService
from tests.fakes import InMemoryTaskStore

# Feste Uhrzeit: Tests sollen an jedem Tag gleich laufen.
NOW = datetime(2026, 3, 1, 10, 0, tzinfo=UTC)


@pytest.fixture
def store() -> InMemoryTaskStore:
    return InMemoryTaskStore()


@pytest.fixture
def service(store: InMemoryTaskStore) -> TaskService:
    return TaskService(store, clock=lambda: NOW)


@pytest.fixture
def client(service: TaskService) -> TestClient:
    """HTTP-Client gegen die App – mit Attrappe statt Datenbank."""
    app = create_app(service, database_ping=lambda: None)
    # raise_server_exceptions=False: Ein 500er soll als Antwort ankommen, nicht als Ausnahme.
    return TestClient(app, raise_server_exceptions=False)
