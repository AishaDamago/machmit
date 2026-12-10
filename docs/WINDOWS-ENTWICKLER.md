# Task-API unter Windows entwickeln und testen (AE)

> **Wichtig:** Unter Windows wird nur **entwickelt und getestet**.
> Ausgeliefert (deployt) wird **ausschließlich** über `git push` → GitHub Actions → Ubuntu-VM (Minikube).
> Docker, Kubernetes oder Ansible braucht ihr unter Windows **nicht**.

## Was das Skript erledigt

`scripts\windows\task-api-native.ps1` prüft zuerst, was schon da ist, und installiert **nur, was fehlt**:

| Baustein | Was passiert |
|---|---|
| VS Code | wird gesucht (`code`), nur bei Bedarf installiert (Benutzerinstallation, keine Adminrechte) |
| Erweiterungen | Python, Python Debugger, Ruff, YAML, GitHub Actions – nur fehlende werden nachinstalliert |
| uv + Python 3.13 | uv wird bei Bedarf installiert, Python 3.13 und alle Pakete landen in `.venv` |
| MariaDB 11.4 | portable Version (ZIP, SHA256 geprüft) in `%LOCALAPPDATA%\task-api-native` – kein Windows-Dienst, kein Admin |
| Datenbanken | `taskdb` (App) und `taskdb_test` (Integrationstests), Benutzer aus `.env` |
| VS Code-Konfiguration | `.vscode\task-api.env`, `launch.json` (F5) und `settings.json` (nur wenn noch nicht vorhanden) |

## 1. Einmalig: Einrichten – Schritt für Schritt

### Schritt 1 · Git installieren (falls noch nicht vorhanden)

PowerShell öffnen und prüfen:

```powershell
git --version
```

Fehlermeldung? Dann installieren, PowerShell schließen und neu öffnen:

```powershell
winget install --id Git.Git -e
```

### Schritt 2 · Eigenes Repository klonen

```powershell
cd $HOME\Documents
git clone https://github.com/<DEIN-NAME>/task-api-training.git
cd task-api-training
```

### Schritt 3 · Skripte erlauben (nur beim allerersten Mal)

```powershell
Set-ExecutionPolicy -Scope CurrentUser RemoteSigned
```

Die Frage mit **J** bzw. **Y** bestätigen.

### Schritt 4 · Setup starten

```powershell
.\scripts\windows\task-api-native.ps1 Setup
```

> [!note] `.env` und `.env.example` – ihr müsst **nichts** vorbereiten
> - `.env.example` liegt im Repository und ist nur eine **Vorlage**. Nicht bearbeiten, nicht löschen.
> - `.env` gibt es nach dem Klonen **noch nicht**. Das Skript legt sie in Schritt 4 selbst an – mit zufälligen Kennwörtern.
> - `.env` wird **nie committet** (steht in `.gitignore`). Jede Person hat ihre eigene.
>
> **Nur wer eigene Kennwörter möchte** (sonst überspringen) – **vor** Schritt 4:
> ```powershell
> Copy-Item .env.example .env
> notepad .env      # beide CHANGE_ME-Werte ersetzen: nur Buchstaben und Ziffern
> ```

Das Setup dauert beim ersten Mal einige Minuten (Downloads). Am Ende stehen dort die Verbindungsdaten, und MariaDB läuft bereits.

Ohne VS Code-Prüfung (z. B. bei einer anderen IDE): `.\scripts\windows\task-api-native.ps1 Setup -SkipVSCode`

### Schritt 5 · Kontrolle

```powershell
.\scripts\windows\task-api-native.ps1 Status    # MariaDB running
.\scripts\windows\task-api-native.ps1 Test      # alles grün
```

> [!warning] Nach dem Setup
> - `.env` **nicht löschen** und `DB_ROOT_PASSWORD` darin **nicht ändern** – sonst passt sie nicht mehr zur Datenbank.
> - Passiert es doch: `.\scripts\windows\task-api-native.ps1 Reset`, dann `Setup` (lokale Testdaten sind weg).

## 2. MariaDB starten – damit die API sie findet

Die API sucht die Datenbank unter **127.0.0.1:3307**. MariaDB läuft im Hintergrund, bis ihr `Stop` ausführt oder Windows neu startet.

`Start` und `Test` starten MariaDB automatisch mit. **Wer in VS Code mit F5 oder im Testing-Bereich arbeitet, startet sie nach jedem Windows-Neustart selbst:**

```powershell
.\scripts\windows\task-api-native.ps1 Db
```

Prüfen, ob sie läuft:

```powershell
.\scripts\windows\task-api-native.ps1 Status
```

Typischer Fehler, wenn MariaDB **nicht** läuft: `Can't connect to MySQL server on '127.0.0.1'` bzw. `Connection refused` → einfach `Db` ausführen.

## 3. API starten

**Variante A – Terminal:**

```powershell
.\scripts\windows\task-api-native.ps1 Start -OpenBrowser
```

→ http://localhost:8080/docs

**Variante B – VS Code (Debuggen mit Haltepunkten):**

1. Ordner in VS Code öffnen.
2. MariaDB läuft? (sonst `Db`)
3. **F5** → „Task-API (lokal, MariaDB)“.

Die Verbindungsdaten liest VS Code aus `.vscode\task-api.env`. Diese Datei wird nicht committet.

## 4. Testen

```powershell
.\scripts\windows\task-api-native.ps1 Test
```

Das prüft wie die Pipeline zuerst den Code-Stil (`ruff check`, `ruff format --check`) und führt dann alle Tests aus (`pytest`).

Oder in VS Code links im **Testing-Bereich** (Reagenzglas-Symbol) → alle Tests ausführen (MariaDB muss laufen).

Formatierung automatisch reparieren: `uv run ruff format .`

## 5. Ausliefern

```powershell
git add .
git commit -m "feat: ..."
git push
```

Danach in GitHub unter **Actions** schauen: Tests laufen bei GitHub, das Deployment läuft auf der Ubuntu-VM.

## Alle Befehle im Überblick

| Befehl | Wirkung |
|---|---|
| `Setup` | alles einrichten (einmalig, darf wiederholt werden) |
| `Db` | nur MariaDB starten (nach Neustart, für F5/Testing in VS Code) |
| `Start [-OpenBrowser]` | API auf Port 8080 starten |
| `Test` | ruff + alle Tests (wie die Pipeline) |
| `Status` | zeigt, ob MariaDB/API laufen |
| `Stop` | MariaDB beenden (die API stoppt ihr mit Strg+C) |
| `Reset` | lokale Datenbank komplett löschen (Neuanfang) |

Andere Ports: `-Port 8081` bzw. `-DbPort 3308`.

## Häufige Probleme

| Problem | Lösung |
|---|---|
| „Ausführung von Skripts ist deaktiviert“ | `Set-ExecutionPolicy -Scope CurrentUser RemoteSigned` |
| `code` wird nach der Installation nicht gefunden | PowerShell/VS Code neu öffnen (PATH wird neu geladen) |
| Port 3307 belegt | `-DbPort 3308` bei **allen** Aufrufen verwenden |
| `.env` gelöscht, Datenbank aber vorhanden | `Reset`, dann `Setup` |
| `git` wird nicht gefunden | Schritt 1, danach PowerShell neu öffnen |
| Tests „skipped“/Verbindungsfehler | MariaDB läuft nicht → `Db` |
