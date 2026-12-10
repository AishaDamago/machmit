# Dozenten-Anleitung: Vom leeren Ubuntu bis zur fertigen CI/CD-Demo

Diese Anleitung trennt bewusst zwischen einmaligen manuellen Schritten und den
Aufgaben, die danach durch GitHub Actions, Ansible, Docker und
Kubernetes automatisiert werden.

## 1. Zielbild

Am Ende gilt:

```text
Hyper-V
`-- Ubuntu-VM
    |-- GitHub Self-hosted Runner
    |-- Ansible
    |-- uv + Python 3.13
    |-- Docker
    |-- kubectl
    |-- Minikube
    `-- Minikube/Kubernetes
        |-- MariaDB StatefulSet + PersistentVolumeClaim
        |-- Task-API Deployment mit zwei Pods
        `-- NodePort-Service fuer HTTP
```

## 2. Was muss zwingend manuell geschehen?

Eine nahezu leere VM kann erst durch GitHub Actions konfiguriert werden, wenn
auf ihr bereits ein registrierter Self-hosted Runner laeuft. Deshalb bleiben
folgende Schritte manuell:

1. Ubuntu-VM anlegen und installieren.
2. Netzwerk pruefen.
3. Minimale Pakete fuer Runner und Download installieren.
4. Repository einmalig nach GitHub hochladen.
5. Self-hosted Runner auf der VM registrieren.
6. Bootstrap-Workflow starten.
7. VM einmal neu starten.
8. Mit `gh auth login` bei GitHub anmelden (fuer eigene Git-Pushes).
9. Deployment-Workflow starten.

Alles ab der Host-Softwareinstallation wird danach reproduzierbar automatisiert.

---

# Phase A: Repository erstmalig zu GitHub bringen

## 3. Leeres GitHub-Repository anlegen

In GitHub:

```text
New repository
-> Repository name festlegen
-> Private oder Public auswaehlen
-> README, .gitignore und License nicht automatisch erzeugen
-> Create repository
```

Das Repository muss leer sein, damit das vorhandene Projekt ohne Konflikt
hochgeladen werden kann.

## 4. Git auf dem Rechner fuer den ersten Push konfigurieren

Der erste Push muss erfolgen, bevor der Bootstrap-Workflow existiert. Deshalb
wird Git auf dem Rechner konfiguriert, auf dem die ZIP-Datei entpackt wurde.
Das kann der Windows-Host oder bereits die Ubuntu-VM sein.

```bash
git config --global user.name "DEIN NAME"
git config --global user.email "DEINE_GITHUB_EMAIL_ODER_NOREPLY_ADRESSE"
git config --global init.defaultBranch main
```

Pruefen:

```bash
git config --global --get user.name
git config --global --get user.email
```

## 5. Projekt initialisieren und pushen

Im entpackten Projektordner:

```bash
git init
git branch -M main
git add .
git status
git commit -m "feat: initialize task api training platform"
```

Remote setzen (HTTPS, Anmeldung vorher mit `gh auth login`, siehe Abschnitt 15):

```bash
git remote add origin https://github.com/DEIN-BENUTZER/DEIN-REPOSITORY.git
git push -u origin main
```

GitHub akzeptiert fuer Git ueber HTTPS kein Kontopasswort. `gh auth setup-git`
hinterlegt das Token der GitHub-CLI fuer Git – ein SSH-Schluessel ist nicht noetig.

Pruefen:

```bash
git remote -v
git branch -vv
```

---

# Phase B: Ubuntu-VM unter Hyper-V vorbereiten

## 6. Hyper-V-VM anlegen

Empfehlung:

```text
Ubuntu 22.04 LTS (Hyper-V-Schnellerstellung)
Generation 2
4 vCPU
8 GB RAM (statisch)
127 GB dynamische Festplatte
Default Switch
Checkpoints aus
```

Automatisch per Skript (Windows, PowerShell **als Administrator**):

```powershell
Set-ExecutionPolicy -Scope Process -ExecutionPolicy Bypass
.\scripts\windows\New-KursVM.ps1 -VMName devops-vm-01
# vorhandene VM (z. B. von Hand per Schnellerstellung angelegt) nur anpassen:
.\scripts\windows\New-KursVM.ps1 -VMName "Ubuntu 22.04 LTS" -AdjustOnly
```

Bei der Ubuntu-Ersteinrichtung:

- Benutzer `devops` anlegen,
- OpenSSH Server ist nicht noetig (gearbeitet wird an der VM-Konsole),
- keine MariaDB direkt auf Ubuntu installieren.

### 6.1 Festplatte vergroessern – physisch (Windows)

Die Schnellerstellung legt nur eine kleine virtuelle Platte an. Minikube braucht
Platz, sonst bricht der Deploy mit `No space left on device` ab.

```powershell
$vm = "devops-vm-01"
Stop-VM -Name $vm                                      # VM muss aus sein
$vhd = (Get-VMHardDiskDrive -VMName $vm).Path
Get-VHD -Path $vhd | Select-Object Path, @{n="GB";e={$_.Size/1GB}}
Resize-VHD -Path $vhd -SizeBytes 127GB                 # nur vergroessern
Set-VMProcessor -VMName $vm -Count 4
Set-VMMemory    -VMName $vm -DynamicMemoryEnabled $false -StartupBytes 8GB
Set-VM          -Name $vm -CheckpointType Disabled
Start-VM -Name $vm
```

(Dasselbe macht `New-KursVM.ps1 -AdjustOnly`.)

### 6.2 Festplatte vergroessern – logisch (in der VM)

Ubuntu sieht die groessere Platte, nutzt sie aber noch nicht. Partition und
Dateisystem ausdehnen – ohne Neustart, Daten bleiben erhalten:

```bash
lsblk                         # sda z. B. 127G, sda1 noch kleiner?
df -h /
findmnt -no SOURCE /          # /dev/sda1 -> Fall A, /dev/mapper/... -> Fall B
sudo apt-get install -y cloud-guest-utils     # growpart
```

Fall A – normale Partition (Schnellerstellung):

```bash
sudo growpart /dev/sda 1      # "NOCHANGE" = schon voll
sudo resize2fs /dev/sda1
df -h /                       # jetzt ca. 120G
```

Fall B – LVM (manuelle Ubuntu-Installation, Partitionsnummer mit lsblk pruefen):

```bash
sudo growpart /dev/sda 3
sudo pvresize /dev/sda3
sudo lvextend -r -l +100%FREE /dev/mapper/ubuntu--vg-ubuntu--lv
df -h /
```

Als Skript: `bash scripts/vm/platte-vergroessern.sh`

> Alles aus 6.2, 8, 9 und 10 in einem Schritt:
> `bash vm-erstkonfiguration.sh --repo https://github.com/<NAME>/<REPO> --token <TOKEN>`
> (Datei `scripts/vm/vm-erstkonfiguration.sh`, Kurzanleitung: `docs/VM-SCHNELLANLEITUNG.md`).

## 7. Netzwerk und System pruefen

Auf der VM anmelden:

```bash
hostnamectl
ip address
ip route
ping -c 3 github.com
```


## 8. Minimale Pakete installieren

Nur die Werkzeuge installieren, die fuer Runner-Download und Bootstrap
zwingend erforderlich sind:

```bash
sudo apt-get update
sudo apt-get install -y ca-certificates curl git openssh-client
```

uv/Python, Docker, kubectl, Minikube und Ansible werden spaeter durch den
Bootstrap-Ablauf installiert.

## 9. Nicht-interaktives sudo fuer die isolierte Demo-VM

GitHub Actions kann kein sudo-Passwort interaktiv eingeben. Fuer diese isolierte
Schulungs-VM:

```bash
echo "devops ALL=(ALL) NOPASSWD: ALL" \
  | sudo tee /etc/sudoers.d/90-devops-training

sudo chmod 0440 /etc/sudoers.d/90-devops-training
sudo visudo -cf /etc/sudoers.d/90-devops-training
```

Erwartung:

```text
/etc/sudoers.d/90-devops-training: parsed OK
```

Sicherheitshinweis: Diese weitreichende Regel ist nur fuer eine isolierte,
wegwerfbare Demo-VM gedacht. Ein produktiver Runner benoetigt restriktivere
Berechtigungen und sollte nicht fuer ungeprueften Code verwendet werden.

---

# Phase C: Self-hosted Runner registrieren

## 10. Runner in GitHub anlegen

Im Repository:

```text
Settings
-> Actions
-> Runners
-> New self-hosted runner
-> Linux
-> x64
```

Die von GitHub angezeigten Befehle exakt auf der VM ausfuehren. GitHub erzeugt
dafuer ein kurzlebiges Registrierungstoken. Dieses Token nicht dokumentieren
oder committen.

Die Befehle sehen so aus (`<NAME>/<REPO>` und `<TOKEN>` ersetzen; das Token gilt
eine Stunde):

```bash
mkdir -p ~/actions-runner && cd ~/actions-runner
VERSION=$(curl -fsSL https://api.github.com/repos/actions/runner/releases/latest | grep -oP '"tag_name": "v\K[^"]+')
curl -fsSL -o runner.tar.gz \
  "https://github.com/actions/runner/releases/download/v${VERSION}/actions-runner-linux-x64-${VERSION}.tar.gz"
tar xzf runner.tar.gz && rm runner.tar.gz
sudo ./bin/installdependencies.sh

./config.sh --url https://github.com/<NAME>/<REPO> --token <TOKEN> \
  --name "$(hostname)" --labels self-hosted,linux,x64 --unattended --replace
```

`./config.sh` nie mit sudo ausfuehren.

Empfohlener Installationsort:

```text
/home/devops/actions-runner
```

Nach der interaktiven Konfiguration:

```bash
cd ~/actions-runner
sudo ./svc.sh install devops
sudo ./svc.sh start
sudo ./svc.sh status
```

In GitHub muss der Runner als `Idle` erscheinen.

Hinweis: Der Runner kann das Repository jetzt bereits mit `actions/checkout`
auschecken. Dafuer ist noch keine persoenliche GitHub-Anmeldung auf der VM noetig.

---

# Phase D: Bootstrap-Workflow ausfuehren

## 11. Workflow starten

In GitHub:

```text
Actions
-> 01 - Bootstrap Ubuntu VM
-> Run workflow
```

Eingaben:

```text
Git-Anzeigename:
DEIN NAME

Git-E-Mail:
bei GitHub hinterlegte E-Mail oder GitHub-No-Reply-Adresse
```

Der Workflow macht Folgendes:

```text
actions/checkout
-> minimales Ansible per Shell installieren
-> ansible/prepare-host.yml ausfuehren
-> Git global fuer den Runner-Benutzer konfigurieren
-> uv installieren und Python 3.13 bereitstellen
-> Docker installieren und aktivieren
-> kubectl installieren
-> Minikube installieren
-> Verzeichnisse und Rechte anlegen
-> Installation pruefen
```

## 12. Bootstrap-Ergebnis pruefen

Nach erfolgreichem Workflow auf der VM:

```bash
git config --global --list
uv --version
uv python find 3.13
docker --version
kubectl version --client
minikube version
ansible-playbook --version
```

Docker kann im noch laufenden Runner-Prozess trotzdem vor dem Neustart eine
Berechtigungsfehlermeldung liefern. Das ist erwartbar.

## 13. VM neu starten

```bash
sudo reboot
```

Danach warten, bis:

```text
GitHub -> Settings -> Actions -> Runners -> Status: Idle
```

Nun pruefen:

```bash
docker info
```

Der Befehl muss ohne `sudo` funktionieren.

---

# Phase E: Persoenlichen Git-Zugang auf der VM einrichten

## 14. Eigenes Arbeitsverzeichnis verwenden

Nicht im Runner-Arbeitsverzeichnis entwickeln:

```text
~/actions-runner/_work
```

Stattdessen:

```bash
mkdir -p ~/Projekte
cd ~/Projekte
```

## 15. Bei GitHub anmelden (gh, ohne SSH-Schluessel)

Die VM meldet sich mit der GitHub-CLI `gh` an. Git benutzt danach HTTPS und das
von `gh` verwaltete Token – ein SSH-Schluessel ist nicht noetig.

```bash
sudo apt-get install -y gh
gh auth login --hostname github.com --git-protocol https --web
gh auth setup-git
gh auth status
```

`gh auth login` zeigt einen Einmal-Code. Diesen im Browser unter
https://github.com/login/device eingeben und bestaetigen. Das Token liegt
danach in `~/.config/gh/hosts.yml` und darf nie committed oder geteilt werden.

## 16. Git-Zustand pruefen

```bash
git config --global --get user.name
git config --global --get user.email
git remote -v
git status
git branch -vv
```

---

# Phase F: Optionale GitHub-Secrets

## 17. Datenbankkennwoerter hinterlegen

Im Repository:

```text
Settings
-> Secrets and variables
-> Actions
-> New repository secret
```

Optional:

```text
TRAINING_DB_PASSWORD
TRAINING_DB_ROOT_PASSWORD
```

Empfohlene zufaellige Werte auf der VM erzeugen:

```bash
openssl rand -hex 32
openssl rand -hex 40
```

Ohne diese Secrets erzeugt `scripts/ensure-database-secret.py` beim ersten
Deployment zufaellige Kennwoerter und speichert sie als Kubernetes Secret.
Vorhandene Secrets werden bei spaeteren Deployments nicht unbemerkt ersetzt.

---

# Phase G: Build- und Deployment-Workflow

## 18. Workflow starten

Der Workflow startet automatisch bei einem Push nach `main` oder manuell:

```text
Actions
-> 02 - Build, Test and Deploy
-> Run workflow
```

## 19. Verify-Job

Der erste Job laeuft auf einem GitHub-gehosteten Runner:

```text
Repository auschecken
-> Python 3.13 und uv einrichten
-> Abhaengigkeiten exakt nach uv.lock installieren (uv sync --frozen)
-> Code-Stil pruefen (ruff), requirements.txt gegen uv.lock pruefen
-> Unit-, API-, Architektur- und Integrationstests ausfuehren (pytest)
```

Die MariaDB-Integrationstests verwenden Testcontainers und starten eine
kurzlebige MariaDB nur fuer den Test.

Pull Requests fuehren nur diesen sicheren Pruefteil aus.

## 20. Deploy-Job

Nur nach erfolgreichem Verify-Job und nicht bei Pull Requests:

```text
Self-hosted Runner
-> Repository auschecken
-> Ansible prueft Host und startet Minikube
-> kubectl legt Namespace training an (k8s/namespace.yaml)
-> Kubernetes Secret fuer MariaDB sicherstellen
-> MariaDB Service und StatefulSet deployen
-> auf MariaDB-Bereitschaft warten
-> Docker-Image task-api:<Commit-SHA> direkt in Minikube bauen
-> Task-API Service, PDB und Deployment anwenden
-> auf Rolling Update warten
-> Smoke-Test ueber HTTP
```

## 21. Was Ansible hier macht

Bootstrap:

```text
Host-Pakete und Werkzeuge installieren
Git konfigurieren
Docker-Dienst und Benutzerrechte konfigurieren
```

Normaler Deployment-Lauf:

```text
Werkzeuge pruefen
Minikube bei Bedarf starten
auf den Kubernetes-Node warten
```

## 22. Was Docker und Kubernetes machen

Docker baut:

```text
task-api:<12 Zeichen des Git-Commit-SHA>
```

Kubernetes betreibt:

```text
mariadb:11.4 als StatefulSet
Task-API als Deployment mit zwei Pods
Services, PersistentVolumeClaim und Secret
```

---

# Phase H: Ergebnis kontrollieren

## 23. Kubernetes-Ressourcen pruefen

```bash
kubectl get statefulset,deployment,pods,service,pvc \
  --namespace training \
  --output wide
```

Erwartung:

```text
mariadb-0                  Running / Ready
task-api-...               Running / Ready
task-api-...               Running / Ready
data-mariadb-0             Bound
Service mariadb            ClusterIP
Service task-api           NodePort 30081
```

## 24. Logs pruefen

```bash
kubectl logs -n training statefulset/mariadb --tail=100
kubectl logs -n training deployment/task-api --tail=100
```

## 25. HTTP testen

Auf der Ubuntu-VM:

```bash
BASE_URL="http://$(minikube ip -p minikube):30081"
curl "${BASE_URL}/api/health" | jq
curl "${BASE_URL}/api/tasks" | jq
```

## 26. Datenbankinitialisierung verstehen

Keine MariaDB-Installation per `apt` ist erforderlich.

```text
Kubernetes startet mariadb:11.4
-> MariaDB-Image liest Werte aus dem Kubernetes Secret
-> Datenbank taskdb und Benutzer taskapp werden erzeugt
-> Task-API verbindet sich mit mariadb:3306
-> Alembic fuehrt beim Start die Migration 0001_create_tasks.py aus
-> Tabelle tasks wird erzeugt
```

## 27. Demo-Daten ueber die API eintragen

```bash
cd ~/Projekte/task-api-training
BASE_URL="http://$(minikube ip -p minikube):30081" \
  ./scripts/seed-demo-data.py
```

Pruefen:

```bash
curl "http://$(minikube ip -p minikube):30081/api/tasks" | jq
```

Die Befuellung ueber die REST-API zeigt den kompletten Datenweg:

```text
HTTP -> Router (FastAPI) -> TaskService -> SqlTaskStore -> SQLAlchemy -> MariaDB
```

## 28. Datenbank direkt inspizieren

Benutzer und Datenbankname aus dem Secret lesen:

```bash
DB_USER="$(kubectl get secret task-api-database -n training \
  -o jsonpath='{.data.database-user}' | base64 --decode)"
DB_NAME="$(kubectl get secret task-api-database -n training \
  -o jsonpath='{.data.database-name}' | base64 --decode)"
```

Interaktive Anmeldung:

```bash
kubectl exec -it -n training mariadb-0 -- \
  mariadb -u "${DB_USER}" -p "${DB_NAME}"
```

In MariaDB:

```sql
SHOW TABLES;
DESCRIBE tasks;
SELECT * FROM tasks;
exit;
```

Das Passwort nur fuer die lokale Demo bei Bedarf anzeigen:

```bash
kubectl get secret task-api-database -n training \
  -o jsonpath='{.data.database-password}' | base64 --decode
echo
```

---

# Phase J: Browserzugriff

## 29. Zugriff von Windows ueber HTTP

Die Minikube-IP beim Docker-Treiber ist vom Windows-Host haeufig nicht direkt
routebar. Fuer die Demonstration deshalb auf der Ubuntu-VM:

```bash
cd ~/Projekte/task-api-training
./scripts/start-port-forward.py
```

Standard:

```text
VM-Port 8081 -> Kubernetes Service task-api:8080
```

Falls UFW aktiv ist:

```bash
sudo ufw allow 8081/tcp
```

Auf Windows:

```text
http://IP_DER_UBUNTU_VM:8081/api/health
```

Der Prozess endet mit dem Terminal oder `Ctrl+C`.

## 30. Feature-Branch erstellen

```bash
cd ~/Projekte/task-api-training
git switch -c feature/demo-change
```

Code aendern und pruefen:

```bash
git status
git diff
```

Committen und pushen:

```bash
git add .
git commit -m "feat: demonstrate rolling update"
git push -u origin feature/demo-change
```

Pull Request erstellen. Der Verify-Job testet, deployt aber nicht.

Nach Review nach `main` mergen. Dadurch startet der Deployment-Job.

## 31. Rolling Update beobachten

Auf der VM:

```bash
kubectl get pods -n training -w
```

Kubernetes startet neue Task-API-Pods mit dem neuen Commit-Image und beendet
die alten Pods erst nach erfolgreicher Readiness. MariaDB und PVC bleiben
bestehen.

Image kontrollieren:

```bash
kubectl get deployment task-api -n training \
  -o jsonpath='{.spec.template.spec.containers[0].image}{"\n"}'
```

---

# Phase L: Wiederholbarkeit und Aufraeumen

## 32. Workflows erneut ausfuehren

- Der Bootstrap-Workflow ist idempotent und kann erneut ausgefuehrt werden.
- `kubectl apply` erkennt den bereits vorhandenen Namespace (unchanged).
- Kubernetes aktualisiert vorhandene Ressourcen deklarativ.
- MariaDB-Daten bleiben im PVC erhalten.
- Das API-Image erhaelt bei jedem Commit einen neuen unveraenderlichen Tag.

## 33. Anwendung entfernen

```bash
cd ~/Projekte/task-api-training
./scripts/cleanup.py
```

## 34. Minikube vollstaendig entfernen

```bash
minikube delete -p minikube
```
