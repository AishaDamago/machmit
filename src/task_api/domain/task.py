"""Das fachliche Task-Modell – unabhängig davon, wo und wie es gespeichert wird."""

from dataclasses import dataclass
from datetime import date, datetime
from enum import StrEnum


class TaskPriority(StrEnum):
    LOW = "LOW"
    MEDIUM = "MEDIUM"
    HIGH = "HIGH"


@dataclass(frozen=True, slots=True)
class Task:
    """Eine Aufgabe. ``frozen=True``: Ein Task-Objekt wird nie verändert, nur ersetzt."""

    id: int
    title: str
    description: str
    priority: TaskPriority
    due_date: date | None
    completed: bool
    created_at: datetime
    updated_at: datetime
