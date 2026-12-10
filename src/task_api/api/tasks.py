"""Endpunkte unter /api/tasks."""

from typing import Annotated

from fastapi import APIRouter, Depends, Path, Query, Response, status

from task_api.api.dependencies import get_task_service
from task_api.api.schemas import (
    CreateTaskRequest,
    TaskCompletionRequest,
    TaskResponse,
    UpdateTaskRequest,
)
from task_api.service import TaskService

router = APIRouter(prefix="/api/tasks", tags=["tasks"])

Service = Annotated[TaskService, Depends(get_task_service)]
TaskId = Annotated[int, Path(gt=0)]


@router.get("")
def find_all(
    service: Service,
    # Begrenzt die Ergebnisgröße, damit eine wachsende Tabelle nicht komplett geladen wird.
    limit: Annotated[int, Query(ge=1, le=100)] = 50,
) -> list[TaskResponse]:
    return [TaskResponse.from_task(task) for task in service.find_all(limit)]


@router.get("/{task_id}")
def find_by_id(task_id: TaskId, service: Service) -> TaskResponse:
    return TaskResponse.from_task(service.find_by_id(task_id))


@router.post("", status_code=status.HTTP_201_CREATED)
def create(request: CreateTaskRequest, service: Service, response: Response) -> TaskResponse:
    created = service.create(request.title, request.description, request.priority, request.due_date)
    response.headers["Location"] = f"/api/tasks/{created.id}"
    return TaskResponse.from_task(created)


@router.put("/{task_id}")
def update(task_id: TaskId, request: UpdateTaskRequest, service: Service) -> TaskResponse:
    updated = service.update(
        task_id, request.title, request.description, request.priority, request.due_date
    )
    return TaskResponse.from_task(updated)


@router.patch("/{task_id}/completion")
def set_completed(
    task_id: TaskId, request: TaskCompletionRequest, service: Service
) -> TaskResponse:
    return TaskResponse.from_task(service.set_completed(task_id, request.completed))


@router.delete("/{task_id}", status_code=status.HTTP_204_NO_CONTENT)
def delete(task_id: TaskId, service: Service) -> Response:
    service.delete(task_id)
    return Response(status_code=status.HTTP_204_NO_CONTENT)
