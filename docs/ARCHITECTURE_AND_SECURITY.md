# Architektur- und Sicherheitsentscheidungen

## Ziel

Das Projekt ist eine verständliche Schulungsanwendung, soll aber zentrale Praktiken aus professionellen Projekten zeigen. Es ist keine vollständige Produktionsplattform.

## Schichten

```text
            ┌──────────── api ─────────────┐
HTTP ──────►│ Router (tasks.py, health.py),│
            │ Schemas (Pydantic), errors.py│
            └──────────────┬───────────────┘
                           ▼
            ┌────────── service ───────────┐
            │ TaskService (Anwendungsfälle,│
            │ fachliche Regeln)            │
            └──────────────┬───────────────┘
                           ▼
            ┌────────── domain ────────────┐        ┌────────── database ──────────┐
            │ Task, TaskPriority, Fehler,  │◄───────│ SqlTaskStore erfüllt          │
            │ TaskStore (Port, Protocol)   │        │ TaskStore, TaskRow, Alembic   │
            └──────────────────────────────┘        └──────────────┬───────────────┘
                                                                   ▼
                                                     SQLAlchemy / PyMySQL / MariaDB
```

| Paket | Aufgabe | darf benutzen |
|---|---|---|
| `api` | HTTP, JSON, Validierung (Pydantic), Statuscodes | `service`, `domain`, FastAPI |
| `service` | Abläufe, Normalisierung, fachliche Regeln, Zeitstempel | `domain` |
| `domain` | Fachobjekte, fachliche Fehler, Port `TaskStore` | nur die Standardbibliothek |
| `database` | Adapter zur Datenbank, Migrationen | `domain`, SQLAlchemy, Alembic |
| `config` | Einstellungen, Middleware, Zusammenstecken (`create_app`) | alles |

**Ports and Adapters:** Die Fachlogik kennt nur den Port `TaskStore` (ein `typing.Protocol`). `SqlTaskStore` ist der Adapter, der den Port mit SQLAlchemy und MariaDB umsetzt. In den Tests ersetzt ihn `tests/fakes.py` (`InMemoryTaskStore`) oder eine Attrappe aus `unittest.mock`.

**Kompositionswurzel:** Nur `config/app.py` (`create_production_app`) kennt alle Teile und steckt sie zusammen. Die Router holen sich den Service über `app.state` (`api/dependencies.py`).

**Automatisch geprüft:** `tests/test_architecture.py` liest alle `import`-Zeilen mit dem Modul `ast` und lässt den Testlauf scheitern, wenn eine Schicht eine verbotene Abhängigkeit bekommt.

**Migrationen:** Das Schema legt Alembic an (`database/migrations/versions/`), nicht SQLAlchemy. Beim Start führt `python -m task_api` alle offenen Migrationen aus. Eine MariaDB-Sperre (`GET_LOCK`) sorgt dafür, dass bei zwei Pods nur einer migriert.

## Kommentare und Docstrings

Jedes Modul beginnt mit einem Docstring, der seine Aufgabe nennt. Kommentare erklären nur Entscheidungen, die nicht direkt aus dem Code hervorgehen, zum Beispiel:

- warum Ergebnislisten begrenzt werden,
- warum numerische Container-IDs verwendet werden,
- warum PR-Code nicht auf dem Self-hosted Runner läuft.

Offensichtliche Zeilen werden nicht kommentiert, damit Kommentare nicht veralten und den Code überladen.

## API-Sicherheit ohne Authentifizierung

Aktuell ist die API absichtlich ohne Anmeldung erreichbar. Trotzdem umgesetzt:

- Validierung von Nutzdaten und Parametern mit Pydantic,
- maximale Ergebnisgröße von 100 Tasks,
- keine Stacktraces oder internen Fehlermeldungen im Client,
- generische Antwort bei unerwarteten Fehlern,
- defensive HTTP-Header,
- Request-ID zur Zuordnung von Anfragen,
- Datenbankzugang nur über Kubernetes Secret.

Die geplante Authentifizierung ist in `AUTHENTICATION_EXTENSION.md` beschrieben.

## CI/CD-Sicherheit

Pull-Request-Code läuft auf `ubuntu-latest`, nicht auf dem Self-hosted Runner. Der Self-hosted Runner hat Zugriff auf Docker, Minikube und lokale Infrastruktur und wird deshalb nur für vertrauenswürdige Commits auf `main` verwendet.

Actions erhalten nur `contents: read`. Beim Checkout werden Git-Zugangsdaten nicht im Arbeitsverzeichnis gespeichert.

## Container und Kubernetes

Task-API:

- numerischer Non-Root-Benutzer,
- Read-only Root-Dateisystem,
- alle Linux Capabilities entfernt,
- kein Service-Account-Token,
- Seccomp RuntimeDefault,
- begrenztes `/tmp`,
- Ressourcenanforderungen und Limits,
- Startup-, Readiness- und Liveness-Probes,
- Graceful Shutdown (Uvicorn, 20 s) und PreStop-Verzögerung.

MariaDB:

- persistenter Datenträger,
- kein Service-Account-Token,
- Seccomp RuntimeDefault,
- nur benötigte Linux Capabilities,
- Startup-, Readiness- und Liveness-Probes,
- Ressourcenlimits.

Die optionale NetworkPolicy wird nicht automatisch angewendet, da nicht jedes Minikube-CNI NetworkPolicies durchsetzt.

## Bewusste Grenzen

Für eine echte Produktionsumgebung fehlen unter anderem:

- HTTPS und Zertifikate (in dieser Kursfassung bewusst weggelassen; die API ist nur über den NodePort per HTTP erreichbar),
- Authentifizierung und Autorisierung,
- externes Secret-Management,
- verschlüsselte Datenträger und Backups,
- Image-Signierung und SBOM,
- zentrale Logs, Metriken und Traces,
- hochverfügbare Datenbank,
- getrennte Cluster für Staging und Produktion,
- vollständig nach Commit-SHA gepinnte GitHub Actions und Container-Digests,
- Schutz gegen gleichzeitige Änderungen desselben Tasks (Optimistic Locking).
