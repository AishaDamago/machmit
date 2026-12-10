"""Task-API für den DevOps-Kurs (Python-Version).

    api  ──►  service  ──►  domain  ◄──  database
    (HTTP)    (Abläufe)     (Fachobjekte,  (MariaDB über SQLAlchemy)
                            Port TaskStore)
    config: Einstellungen, Middleware, Zusammenstecken

Pakete (Schichten) von innen nach außen:

- ``domain``   – fachliches Modell und Port ``TaskStore``. Kennt keine Technik.
- ``service``  – Anwendungsfälle (anlegen, ändern, …). Kennt nur ``domain``.
- ``database`` – Adapter ``SqlTaskStore`` (SQLAlchemy, MariaDB) und Migrationen (Alembic).
- ``api``      – HTTP-Schnittstelle (FastAPI). Spricht nur mit dem Service.
- ``config``   – Einstellungen, Middleware und das Zusammenstecken aller Teile.

Die Regeln prüft ``tests/test_architecture.py`` bei jedem Testlauf.
"""

__version__ = "3.0.0"
