"""Orchestriert die Anwendungsfälle der Task-API.

Die Form der HTTP-Daten (Pflichtfelder, Längen, Typen) prüft die API-Schicht.
Diese Klasse übernimmt Normalisierung und fachliche Regeln.
"""

from collections.abc import Callable
from datetime import UTC, date, datetime

from task_api.domain import MAX_LIST_SIZE, InvalidTaskError, Task, TaskPriority, TaskStore


def utc_now() -> datetime:
    return datetime.now(UTC)


class TaskService:
    def __init__(self, store: TaskStore, clock: Callable[[], datetime] = utc_now) -> None:
        self._store = store
        self._clock = clock

    def find_all(self, limit: int) -> list[Task]:
        safe_limit = min(max(limit, 1), MAX_LIST_SIZE)
        return self._store.find_first(safe_limit)

    def find_by_id(self, task_id: int) -> Task:
        return self._store.find_by_id(task_id)

    def create(
        self,
        title: str,
        description: str | None,
        priority: TaskPriority,
        due_date: date | None,
    ) -> Task:
        now = self._clock()
        return self._store.create(
            _normalize_title(title),
            _normalize_description(description),
            priority,
            _check_due_date(due_date, now),
            now,
        )

    def update(
        self,
        task_id: int,
        title: str,
        description: str | None,
        priority: TaskPriority,
        due_date: date | None,
    ) -> Task:
        now = self._clock()
        return self._store.update(
            task_id,
            _normalize_title(title),
            _normalize_description(description),
            priority,
            _check_due_date(due_date, now),
            now,
        )

    def set_completed(self, task_id: int, completed: bool) -> Task:
        return self._store.set_completed(task_id, completed, self._clock())

    def delete(self, task_id: int) -> None:
        self._store.delete(task_id)


def _normalize_title(title: str) -> str:
    normalized = title.strip()
    if not normalized:
        raise InvalidTaskError("title", "Der Titel darf nicht nur aus Leerzeichen bestehen")
    return normalized


def _normalize_description(description: str | None) -> str:
    return "" if description is None else description.strip()


def _check_due_date(due_date: date | None, now: datetime) -> date | None:
    if due_date is not None and due_date < now.date():
        raise InvalidTaskError(
            "dueDate", "Das Fälligkeitsdatum darf nicht in der Vergangenheit liegen"
        )
    return due_date
