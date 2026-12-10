"""Unit-Tests für die Fachlogik – ganz ohne Datenbank und ohne HTTP."""

from datetime import date
from unittest.mock import create_autospec

import pytest

from task_api.domain import InvalidTaskError, TaskPriority, TaskStore
from task_api.service import TaskService
from tests.conftest import NOW
from tests.fakes import InMemoryTaskStore


def test_create_trims_title_and_description(service: TaskService) -> None:
    task = service.create("  Einkaufen  ", "  Milch  ", TaskPriority.HIGH, None)

    assert task.title == "Einkaufen"
    assert task.description == "Milch"
    assert task.completed is False


def test_create_without_description_stores_empty_text(service: TaskService) -> None:
    task = service.create("Titel", None, TaskPriority.LOW, None)

    assert task.description == ""


def test_create_passes_normalized_values_to_store() -> None:
    # Attrappe mit unittest.mock: Wir prüfen, WIE der Service den Port aufruft.
    store = create_autospec(TaskStore, instance=True)
    service = TaskService(store, clock=lambda: NOW)

    service.create(" Titel ", None, TaskPriority.MEDIUM, date(2030, 1, 1))

    store.create.assert_called_once_with("Titel", "", TaskPriority.MEDIUM, date(2030, 1, 1), NOW)


def test_find_all_limits_list_size() -> None:
    store = create_autospec(TaskStore, instance=True)
    service = TaskService(store, clock=lambda: NOW)

    service.find_all(500)
    service.find_all(0)

    assert [c.args for c in store.find_first.call_args_list] == [(100,), (1,)]


def test_title_with_only_spaces_is_rejected(service: TaskService) -> None:
    with pytest.raises(InvalidTaskError) as error:
        service.create("   ", None, TaskPriority.LOW, None)

    assert error.value.field == "title"


def test_due_date_in_the_past_is_rejected(service: TaskService) -> None:
    with pytest.raises(InvalidTaskError) as error:
        service.create("Zu spät", None, TaskPriority.LOW, date(2020, 1, 1))

    assert error.value.field == "dueDate"


def test_due_date_today_is_allowed(service: TaskService) -> None:
    task = service.create("Heute", None, TaskPriority.LOW, NOW.date())

    assert task.due_date == NOW.date()


def test_delete_removes_task(service: TaskService, store: InMemoryTaskStore) -> None:
    task = service.create("Weg damit", None, TaskPriority.LOW, None)

    service.delete(task.id)

    assert store.tasks == {}
