"""Schicht domain: das fachliche Modell (Task, Priorität, fachliche Fehler) und der Port TaskStore.

Darf nutzen: nur die Python-Standardbibliothek.
Darf nicht nutzen: service, api, database, config, FastAPI, Pydantic, SQLAlchemy.
"""

from task_api.domain.errors import InvalidTaskError, TaskNotFoundError
from task_api.domain.store import MAX_LIST_SIZE, TaskStore
from task_api.domain.task import Task, TaskPriority

__all__ = [
    "MAX_LIST_SIZE",
    "InvalidTaskError",
    "Task",
    "TaskNotFoundError",
    "TaskPriority",
    "TaskStore",
]
