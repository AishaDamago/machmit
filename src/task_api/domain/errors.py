"""Fachliche Fehler. Welche HTTP-Statuscodes daraus werden, entscheidet die API-Schicht."""


class TaskNotFoundError(Exception):
    """Es gibt keine Aufgabe mit dieser ID."""

    def __init__(self, task_id: int) -> None:
        super().__init__(f"Task {task_id} wurde nicht gefunden")
        self.task_id = task_id


class InvalidTaskError(ValueError):
    """Die Daten verletzen eine fachliche Regel (z. B. Fälligkeit in der Vergangenheit)."""

    def __init__(self, field: str, message: str) -> None:
        super().__init__(message)
        self.field = field
        self.message = message
