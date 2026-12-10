# Task-API

Basis-URL lokal über Minikube: `http://MINIKUBE-IP:30081` · mit Docker Compose: `http://127.0.0.1:8080`

Die vollständige, automatisch erzeugte Beschreibung (OpenAPI) liefert die Anwendung selbst:
`/docs` (Weboberfläche zum Ausprobieren) und `/openapi.json`.

## Endpunkte

| Methode | Pfad | Zweck | Erfolg |
|---|---|---|---|
| GET | `/api/health` | Anwendung und Datenbank prüfen | 200 |
| GET | `/health/live` | Liveness-Probe (ohne Datenbank) | 200 |
| GET | `/health/ready` | Readiness-Probe (mit Datenbank) | 200 / 503 |
| GET | `/api/tasks?limit=50` | Tasks lesen (1–100) | 200 |
| GET | `/api/tasks/{id}` | einzelnen Task lesen | 200 |
| POST | `/api/tasks` | Task anlegen | 201 + `Location` |
| PUT | `/api/tasks/{id}` | Task vollständig ändern | 200 |
| PATCH | `/api/tasks/{id}/completion` | Erledigt-Status ändern | 200 |
| DELETE | `/api/tasks/{id}` | Task löschen | 204 |

## Felder eines Tasks

| Feld | Typ | Regel |
|---|---|---|
| `title` | Text | Pflicht, 1–120 Zeichen, nicht nur Leerzeichen |
| `description` | Text | optional, bis 1000 Zeichen |
| `priority` | `LOW`, `MEDIUM`, `HIGH` | Pflicht |
| `dueDate` | Datum `JJJJ-MM-TT` | optional, nicht in der Vergangenheit |
| `completed` | `true`/`false` | nur über `PATCH …/completion` |

## Beispiel: Task anlegen

```bash
curl -i -X POST http://127.0.0.1:8080/api/tasks \
  -H 'Content-Type: application/json' \
  -d '{"title": "CI/CD erklären", "priority": "HIGH", "dueDate": "2030-12-31"}'
```

Fehlerantworten der Fachlogik kommen als `application/problem+json` (RFC 9457) mit `type`, `title`, `status`, `detail` und `instance`.
