"""Form der JSON-Daten an der HTTP-Schnittstelle (Pydantic).

Pydantic prüft Typen, Pflichtfelder und Längen, bevor der Code im Router läuft.
In JSON heißen die Felder ``dueDate`` usw. (camelCase), in Python ``due_date`` (snake_case).
"""

from datetime import date, datetime

from pydantic import BaseModel, ConfigDict, Field
from pydantic.alias_generators import to_camel

from task_api.domain import Task, TaskPriority


class ApiModel(BaseModel):
    model_config = ConfigDict(alias_generator=to_camel, validate_by_name=True)


class CreateTaskRequest(ApiModel):
    title: str = Field(min_length=1, max_length=120)
    description: str | None = Field(default=None, max_length=1000)
    priority: TaskPriority
    due_date: date | None = None


class UpdateTaskRequest(CreateTaskRequest):
    pass


class TaskCompletionRequest(ApiModel):
    completed: bool


class TaskResponse(ApiModel):
    id: int
    title: str
    description: str
    priority: TaskPriority
    due_date: date | None
    completed: bool
    created_at: datetime
    updated_at: datetime

    @classmethod
    def from_task(cls, task: Task) -> "TaskResponse":
        return cls(
            id=task.id,
            title=task.title,
            description=task.description,
            priority=task.priority,
            due_date=task.due_date,
            completed=task.completed,
            created_at=task.created_at,
            updated_at=task.updated_at,
        )
