# Task-API – Kursprojekt DevOps (Python-Version) :D

Eine kleine REST-Anwendung zur Verwaltung von Aufgaben („Tasks“). An ihr lernt ihr im Kurs den ganzen Weg vom Quellcode bis zum Betrieb: **Git → Tests → Container → Kubernetes → Pipeline → Automatisierung → Überwachung**.

| Baustein | Version |
|---|---|
| Python | 3.13 |
| Paket- und Umgebungsverwaltung | uv 0.11 (`pyproject.toml`, `uv.lock`) |
| Web-Framework | FastAPI 0.165, Uvicorn |
| Datenbankzugriff / Migrationen | SQLAlchemy 2.1, Alembic 1.20, PyMySQL |
| Tests | pytest 9, Testcontainers |
| Datenbank | MariaDB 11.4 |
| Container / Cluster | Docker, Docker Compose, Minikube (Kubernetes) |
| Automatisierung | GitHub Actions, Ansible, Python-Skripte |

## Schnellstart

Alle Befehle im Projektordner auf der Kurs-VM ausführen.

**1. Abhängigkeiten installieren und testen**

```bash
uv sync                 # legt .venv an und installiert alles exakt nach uv.lock
uv run pytest           # Unit-, API-, Architektur- und Integrationstests
```

Am Ende steht z. B. `31 passed`. Die Integrationstests starten eine Wegwerf-MariaDB mit Testcontainers (braucht Docker).

**2. Mit Docker Compose starten (Anwendung + Datenbank)**

```bash
cp .env.example .env
sed -i "s/^DB_PASSWORD=.*/DB_PASSWORD=$(openssl rand -hex 24)/" .env
sed -i "s/^DB_ROOT_PASSWORD=.*/DB_ROOT_PASSWORD=$(openssl rand -hex 24)/" .env
docker compose up -d --build
curl -s http://127.0.0.1:8080/api/health
```

Die interaktive API-Dokumentation steht unter `http://127.0.0.1:8080/docs` (im Browser der VM bzw. mit `curl`).

**3. In Kubernetes (Minikube) ausrollen**

```bash
./scripts/deploy-local.py
curl -s "http://$(minikube ip):30081/api/health"
```

### Unter Windows (ohne VM)

Voraussetzung: Docker Desktop (läuft, Linux-Container). Für `Dev` und `Test` zusätzlich uv – Python 3.13 installiert uv selbst. In PowerShell im Projektordner:

```powershell
Set-ExecutionPolicy -Scope Process -ExecutionPolicy Bypass
.\scripts\windows\task-api.ps1 Start -OpenBrowser   # API + MariaDB mit Docker Compose
.\scripts\windows\task-api.ps1 Test                 # ruff + alle Tests wie in der Pipeline
.\scripts\windows\task-api.ps1 Dev                  # nur MariaDB in Docker, API mit uv (zum Entwickeln)
.\scripts\windows\task-api.ps1 Stop                 # alles stoppen, Daten bleiben
```

Fehlende Werkzeuge installiert das Skript selbst: uv ohne Adminrechte, WSL 2 und Docker Desktop mit Adminabfrage und anschließendem Windows-Neustart (danach das Skript erneut starten). Mit `-NoInstall` nur melden. Kubernetes/Minikube, Ansible und der Deploy-Job der Pipeline brauchen Linux (Kurs-VM oder WSL).

**Ganz ohne Docker** (nativ, ohne Adminrechte): `scripts\windows\task-api-native.ps1` installiert uv und eine portable MariaDB 11.4 nach `%LOCALAPPDATA%\task-api-native` und startet die API direkt unter Windows:

```powershell
.\scripts\windows\task-api-native.ps1 Start -OpenBrowser   # Setup beim ersten Mal, dann API auf http://localhost:8080
.\scripts\windows\task-api-native.ps1 Test                 # ruff + alle Tests gegen die lokale MariaDB
.\scripts\windows\task-api-native.ps1 Setup                # einmalig: VS Code, uv, Python 3.13, MariaDB (nur Fehlendes)
.\scripts\windows\task-api-native.ps1 Db                   # nach einem Windows-Neustart: MariaDB starten
.\scripts\windows\task-api-native.ps1 Stop                 # MariaDB stoppen, Daten bleiben
```

Schritt-für-Schritt-Anleitung für Entwicklerinnen und Entwickler: [docs/WINDOWS-ENTWICKLER.md](docs/WINDOWS-ENTWICKLER.md). Unter Windows wird nur entwickelt und getestet – ausgeliefert wird über `git push` → Pipeline → Ubuntu-VM.

## Aufbau der Anwendung

```text
api  ──►  service  ──►  domain  ◄──  database
(HTTP,    (Abläufe,     (Fachobjekte,  (MariaDB über SQLAlchemy,
 FastAPI)  Regeln)       Port TaskStore) Migrationen mit Alembic)
                  config: Einstellungen, Middleware, Zusammenstecken
```

Die Regeln prüft `tests/test_architecture.py` bei jedem Testlauf. Mehr: [`docs/ARCHITECTURE_AND_SECURITY.md`](docs/ARCHITECTURE_AND_SECURITY.md).

## Projektordner

```text
src/task_api/         Anwendungscode (api, service, domain, database, config)
src/task_api/database/migrations/   Datenbank-Migrationen (Alembic)
tests/                Unit-, API-, Architektur- und Integrationstests
pyproject.toml        Projektbeschreibung: Python-Version, Abhängigkeiten, Werkzeuge
uv.lock               exakte Versionen aller Abhängigkeiten (nicht von Hand ändern)
requirements.txt      aus uv.lock erzeugt, für das Docker-Image (mit Prüfsummen)
Dockerfile            Bauanleitung für das Container-Image
compose.yaml          lokaler Start mit Datenbank
k8s/                  Kubernetes-Dateien (Namespace, Deployment, Service, MariaDB …)
.github/workflows/    Pipelines: 01 Bootstrap der VM, 02 Build, Test and Deploy
ansible/              VM einrichten und prüfen
scripts/              Hilfsskripte in Python (Deployment, Secret, Smoke-Test …)
docs/                 Dokumentation
```

## Wichtige Befehle

| Zweck | Befehl |
|---|---|
| Tests | `uv run pytest` |
| nur schnelle Tests (ohne Datenbank) | `uv run pytest -m "not integration"` |
| Testabdeckung | `uv run pytest --cov=task_api --cov-report=term-missing` |
| Code-Stil prüfen / reparieren | `uv run ruff check .` · `uv run ruff format .` |
| Anwendung lokal ohne Docker | `DB_HOST=127.0.0.1 DB_PASSWORD=… uv run python -m task_api` |
| neue Bibliothek | `uv add <paket>`, danach `requirements.txt` neu erzeugen (siehe unten) |
| requirements.txt neu erzeugen | `uv export --no-dev --no-emit-project --no-header -o requirements.txt` |
| neue Migration anlegen | Datei in `src/task_api/database/migrations/versions/` (Vorlage: `0001_…`) |

## Automatischer Ablauf der Pipeline

```text
Pull Request  → Job "verify" (GitHub-Runner): ruff, requirements-Check, pytest
Push auf main → Job "verify" und danach Job "deploy" (euer Runner auf der VM):
                Ansible prüft die VM → Namespace → MariaDB →
                Image bauen → Task-API ausrollen → Smoke-Test
```

## Zugriff

```bash
# HTTP über den NodePort
curl "http://$(minikube ip):30081/api/health"
```

HTTPS (Ingress, Zertifikate) und OpenTofu sind in dieser Kursfassung bewusst weggelassen.

## Dokumentation

- [`docs/API.md`](docs/API.md): Endpunkte
- [`docs/ARCHITECTURE_AND_SECURITY.md`](docs/ARCHITECTURE_AND_SECURITY.md): Aufbau und Sicherheitsentscheidungen
- [`docs/GIT_VERSIONIERUNG_UND_ZUGRIFF.md`](docs/GIT_VERSIONIERUNG_UND_ZUGRIFF.md): Git und GitHub-Anmeldung
- [`docs/VM_EINRICHTUNG.md`](docs/VM_EINRICHTUNG.md): neue Kurs-VM einrichten (ausfuehrlich)
- [`docs/VM-SCHNELLANLEITUNG.md`](docs/VM-SCHNELLANLEITUNG.md): Checkliste VM – Platte vergroessern, curl/git, Runner, Bootstrap, alle Befehle einzeln
- [`docs/WINDOWS-ENTWICKLER.md`](docs/WINDOWS-ENTWICKLER.md): unter Windows entwickeln und testen
- [`docs/AUTHENTICATION_EXTENSION.md`](docs/AUTHENTICATION_EXTENSION.md): Ausblick Anmeldung
