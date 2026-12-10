"""Abbildung der Tabelle ``tasks`` für SQLAlchemy.

Die Tabelle selbst legt **nicht** SQLAlchemy an, sondern die Migration
``migrations/versions/0001_create_tasks.py`` (wie Flyway in der Java-Version).
"""

from datetime import date, datetime

from sqlalchemy import BigInteger, Boolean, Date, DateTime, String
from sqlalchemy.orm import DeclarativeBase, Mapped, mapped_column


class Base(DeclarativeBase):
    pass


class TaskRow(Base):
    __tablename__ = "tasks"

    id: Mapped[int] = mapped_column(BigInteger, primary_key=True, autoincrement=True)
    title: Mapped[str] = mapped_column(String(120))
    description: Mapped[str] = mapped_column(String(1000))
    priority: Mapped[str] = mapped_column(String(20))
    due_date: Mapped[date | None] = mapped_column(Date)
    completed: Mapped[bool] = mapped_column(Boolean, default=False)
    # Zeitpunkte werden als UTC ohne Zeitzone gespeichert (DATETIME(6) in MariaDB).
    created_at: Mapped[datetime] = mapped_column(DateTime)
    updated_at: Mapped[datetime] = mapped_column(DateTime)
