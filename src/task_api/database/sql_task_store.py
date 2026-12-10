"""Adapter: setzt den Port ``TaskStore`` mit SQLAlchemy und MariaDB um."""

from datetime import UTC, date, datetime

from sqlalchemy import select
from sqlalchemy.orm import Session, sessionmaker

from task_api.database.models import TaskRow
from task_api.domain import Task, TaskNotFoundError, TaskPriority


class SqlTaskStore:
    def __init__(self, sessions: sessionmaker[Session]) -> None:
        self._sessions = sessions

    def find_first(self, limit: int) -> list[Task]:
        with self._sessions() as session:
            rows = session.scalars(select(TaskRow).order_by(TaskRow.id).limit(limit))
            return [_to_domain(row) for row in rows]

    def find_by_id(self, task_id: int) -> Task:
        with self._sessions() as session:
            return _to_domain(_get_or_raise(session, task_id))

    def create(
        self,
        title: str,
        description: str,
        priority: TaskPriority,
        due_date: date | None,
        now: datetime,
    ) -> Task:
        with self._sessions.begin() as session:
            row = TaskRow(
                title=title,
                description=description,
                priority=priority.value,
                due_date=due_date,
                completed=False,
                created_at=_to_db(now),
                updated_at=_to_db(now),
            )
            session.add(row)
            session.flush()  # schickt das INSERT, danach kennt row.id die neue ID
            return _to_domain(row)

    def update(
        self,
        task_id: int,
        title: str,
        description: str,
        priority: TaskPriority,
        due_date: date | None,
        now: datetime,
    ) -> Task:
        with self._sessions.begin() as session:
            row = _get_or_raise(session, task_id)
            row.title = title
            row.description = description
            row.priority = priority.value
            row.due_date = due_date
            row.updated_at = _to_db(now)
            session.flush()
            return _to_domain(row)

    def set_completed(self, task_id: int, completed: bool, now: datetime) -> Task:
        with self._sessions.begin() as session:
            row = _get_or_raise(session, task_id)
            row.completed = completed
            row.updated_at = _to_db(now)
            session.flush()
            return _to_domain(row)

    def delete(self, task_id: int) -> None:
        with self._sessions.begin() as session:
            session.delete(_get_or_raise(session, task_id))


def _get_or_raise(session: Session, task_id: int) -> TaskRow:
    row = session.get(TaskRow, task_id)
    if row is None:
        raise TaskNotFoundError(task_id)
    return row


def _to_db(value: datetime) -> datetime:
    """MariaDB speichert DATETIME ohne Zeitzone – wir speichern immer UTC."""
    return value.astimezone(UTC).replace(tzinfo=None)


def _from_db(value: datetime) -> datetime:
    return value.replace(tzinfo=UTC)


def _to_domain(row: TaskRow) -> Task:
    return Task(
        id=row.id,
        title=row.title,
        description=row.description,
        priority=TaskPriority(row.priority),
        due_date=row.due_date,
        completed=row.completed,
        created_at=_from_db(row.created_at),
        updated_at=_from_db(row.updated_at),
    )
