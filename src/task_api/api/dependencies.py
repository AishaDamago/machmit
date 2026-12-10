"""Woher die Router ihre Helfer bekommen. ``config/app.py`` legt sie in ``app.state`` ab."""

from collections.abc import Callable

from fastapi import Request

from task_api.service import TaskService


def get_task_service(request: Request) -> TaskService:
    return request.app.state.task_service


def get_database_ping(request: Request) -> Callable[[], None]:
    return request.app.state.database_ping
