"""Einstellungen aus Umgebungsvariablen (12-Factor-Prinzip „Config“).

In Docker Compose kommen die Werte aus ``.env``, in Kubernetes aus ConfigMap und Secret.
"""

from pydantic import SecretStr
from pydantic_settings import BaseSettings


class Settings(BaseSettings):
    app_name: str = "task-api-training"
    db_host: str = "localhost"
    db_port: int = 3306
    db_name: str = "taskdb"
    db_username: str = "taskapp"
    # Nur lokaler Entwicklungs-Fallback. In Kubernetes kommt das Kennwort aus einem Secret.
    db_password: SecretStr = SecretStr("taskapp-local-only")
    db_pool_size: int = 10
    port: int = 8080
    log_level: str = "INFO"
