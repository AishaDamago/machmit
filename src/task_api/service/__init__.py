"""Schicht service: die Anwendungsfälle (anlegen, ändern, erledigen, löschen) und fachliche Regeln.

Darf nutzen: domain.
Darf nicht nutzen: api, database, config, FastAPI, Pydantic, SQLAlchemy.
"""

from task_api.service.task_service import TaskService

__all__ = ["TaskService"]
