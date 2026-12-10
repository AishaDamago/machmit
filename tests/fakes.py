"""Attrappe für den Port TaskStore: speichert Aufgaben einfach in einem Dictionary."""

from dataclasses import replace
from datetime import date, datetime

from task_api.domain import Task, TaskNotFoundError, TaskPriority


class InMemoryTaskStore:
    def __init__(self) -> None:
        self.tasks: dict[int, Task] = {}
        self._next_id = 1

    def find_first(self, limit: int) -> list[Task]:
        return [self.tasks[task_id] for task_id in sorted(self.tasks)][:limit]

    def find_by_id(self, task_id: int) -> Task:
        try:
            return self.tasks[task_id]
        except KeyError:
            raise TaskNotFoundError(task_id) from None

    def create(
        self,
        title: str,
        description: str,
        priority: TaskPriority,
        due_date: date | None,
        now: datetime,
    ) -> Task:
        task = Task(self._next_id, title, description, priority, due_date, False, now, now)
        self.tasks[task.id] = task
        self._next_id += 1
        return task

    def update(
        self,
        task_id: int,
        title: str,
        description: str,
        priority: TaskPriority,
        due_date: date | None,
        now: datetime,
    ) -> Task:
        task = replace(
            self.find_by_id(task_id),
            title=title,
            description=description,
            priority=priority,
            due_date=due_date,
            updated_at=now,
        )
        self.tasks[task_id] = task
        return task

    def set_completed(self, task_id: int, completed: bool, now: datetime) -> Task:
        task = replace(self.find_by_id(task_id), completed=completed, updated_at=now)
        self.tasks[task_id] = task
        return task

    def delete(self, task_id: int) -> None:
        self.find_by_id(task_id)
        del self.tasks[task_id]
