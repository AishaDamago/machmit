"""Port (Schnittstelle) für das Speichern von Aufgaben.

Die Fachlogik (``TaskService``) arbeitet nur mit diesem Protokoll. Sie weiß nicht,
ob die Aufgaben in MariaDB, in einer anderen Datenbank oder – im Test – in einer
Attrappe liegen. Die echte Umsetzung ist der Adapter ``task_api.database.SqlTaskStore``.

Bild dazu: Der Port ist die Steckdose, der Adapter ist der Stecker.
"""

from datetime import date, datetime
from typing import Protocol

from task_api.domain.task import Task, TaskPriority

MAX_LIST_SIZE = 100


class TaskStore(Protocol):
    def find_first(self, limit: int) -> list[Task]: ...

    def find_by_id(self, task_id: int) -> Task: ...

    def create(
        self,
        title: str,
        description: str,
        priority: TaskPriority,
        due_date: date | None,
        now: datetime,
    ) -> Task: ...

    def update(
        self,
        task_id: int,
        title: str,
        description: str,
        priority: TaskPriority,
        due_date: date | None,
        now: datetime,
    ) -> Task: ...

    def set_completed(self, task_id: int, completed: bool, now: datetime) -> Task: ...

    def delete(self, task_id: int) -> None: ...
