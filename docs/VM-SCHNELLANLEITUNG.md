---
tags: [devops-kurs, hyper-v, ubuntu, runner, anleitung]
stand: 2026-12-09
---

# Ubuntu-VM für Deploy und Betrieb – Anleitung

> [!summary] Rollen
> - **Windows:** entwickeln und testen (lokal).
> - **Ubuntu-VM:** hier wird nach jedem Push auf `main` **ausgerollt und betrieben** – automatisch durch die Pipeline (GitHub-Runner → Ansible → Minikube).

## Dateien im Repository

| Datei | Wo ausführen | Wofür |
|---|---|---|
| `scripts/windows/New-KursVM.ps1` | Windows, PowerShell **als Administrator** | VM anlegen (Ubuntu 22.04, 127 GB, 4 vCPU, 8 GB) oder vorhandene VM anpassen |
| `scripts/vm/vm-erstkonfiguration.sh` | Ubuntu-VM | Platte vergrößern, Update, **curl + git**, sudo ohne Passwort, **Runner** registrieren |
| `scripts/vm/platte-vergroessern.sh` | Ubuntu-VM | nur die Platte vergrößern (steckt auch in `vm-erstkonfiguration.sh`) |
| `scripts/vm/kurs-tools-installieren.sh` | Ubuntu-VM | **optional** – alle Werkzeuge von Hand inkl. VS Code; für die Pipeline **nicht** nötig (das macht der Bootstrap) |

Ausführliche Fassung mit Hintergründen: `docs/VM_EINRICHTUNG.md`.

---

## Teil A – VM anlegen (Windows)

- [ ] PowerShell **als Administrator** im Ordner mit `New-KursVM.ps1`:

```powershell
Set-ExecutionPolicy -Scope Process -ExecutionPolicy Bypass
.\New-KursVM.ps1 -VMName devops-vm-01
```

> [!tip] Falls das Skript Ubuntu 22.04 nicht in der Schnellerstellung findet
> 1. Hyper-V-Manager → **Schnellerstellung** → *Ubuntu 22.04 LTS* → VM erstellen (nicht starten).
> 2. Dann anpassen (Platte 127 GB, 4 vCPU, 8 GB RAM, Checkpoints aus):
> ```powershell
> .\New-KursVM.ps1 -VMName "Ubuntu 22.04 LTS" -AdjustOnly
> ```

- [ ] VM startet, Fenster öffnet sich

---

## Teil B – Erster Start (in der VM)

- [ ] Ersteinrichtung: Sprache, Tastatur, Zeitzone
- [ ] Benutzer **`devops`** anlegen
- [ ] Anmelden, Terminal öffnen: **Strg + Alt + T**

---

## Teil C – GitHub vorbereiten (Browser)

- [ ] **Repository** anlegen: github.com → **+** → **Import repository**
  - URL: `https://github.com/<DOZENT>/devops-kurs-python` · Name: `task-api-training` · **Private**
- [ ] **Settings → Actions → General** → „Allow all actions and reusable workflows“ → **Save**
- [ ] Reiter **Actions**: falls „I understand my workflows…“ erscheint → anklicken
- [ ] **Runner-Token** holen: **Settings → Actions → Runners → New self-hosted runner → Linux → x64** → die lange Zeichenkette hinter `--token` kopieren (gilt **1 Stunde**)

---

## Teil D – Erstkonfiguration der VM (curl, git, Runner)

### D1 · Skript in die VM holen
Im Terminal der VM (Dozenten-Repo ist öffentlich):

```bash
cd ~
wget -q https://raw.githubusercontent.com/<DOZENT>/devops-kurs-python/main/scripts/vm/vm-erstkonfiguration.sh
```

> [!note] Ohne Internetzugriff auf das Dozenten-Repo
> `nano ~/vm-erstkonfiguration.sh` öffnen, den Inhalt der Datei aus diesem Paket hineinkopieren (in der erweiterten Sitzung funktioniert Strg+Shift+V), `Strg+O`, Enter, `Strg+X`.

### D2 · Ausführen
`<DEIN-NAME>` und `<TOKEN>` ersetzen:

```bash
bash ~/vm-erstkonfiguration.sh --repo https://github.com/<DEIN-NAME>/task-api-training --token <TOKEN>
```

Das Skript macht:
1. Partition auf die volle Platte vergrößern
2. System aktualisieren, **curl** und **git** installieren
3. **sudo ohne Passwort** (`/etc/sudoers.d/90-devops-training`)
4. **Runner** herunterladen, registrieren, als Dienst starten

- [ ] Kontrolle: `/ hat jetzt ~120 GB`
- [ ] Kontrolle: am Ende „Runner läuft als Dienst“, in GitHub **Settings → Actions → Runners** Status **Idle**

> [!warning] Meldet das Skript „Weniger als 60 GB“
> Die virtuelle Platte ist noch klein: VM herunterfahren → unter Windows `.\New-KursVM.ps1 -VMName "<VM-NAME>" -AdjustOnly` → VM starten → `bash ~/vm-erstkonfiguration.sh …` erneut.

---

## Teil E – Bootstrap, Neustart, Pipeline (Browser + VM)

- [ ] GitHub: **Actions → „01 - Bootstrap Ubuntu VM“ → Run workflow** (Name, E-Mail) → warten bis **grün**
  - installiert Ansible, Docker, Docker Compose, kubectl, Minikube, uv, Python 3.13
- [ ] VM neu starten:

```bash
sudo reboot
```

- [ ] Nach dem Anmelden prüfen:

```bash
systemctl is-active 'actions.runner.*'      # active
id -nG | grep -w docker                     # docker
docker ps                                   # kein "permission denied"
df -h /                                     # ca. 120G
```

- [ ] Optional: **Settings → Secrets and variables → Actions** → `TRAINING_DB_PASSWORD`, `TRAINING_DB_ROOT_PASSWORD` (je `openssl rand -hex 24`)
- [ ] GitHub: **Actions → „02 - Build, Test and Deploy“ → Run workflow** → `main` (erster Lauf 10–20 min)
- [ ] Ergebnis prüfen:

```bash
kubectl get pods -n training                        # 3 Pods, alle 1/1 Running
curl -s "http://$(minikube ip):30081/api/health"    # "status":"UP","database":"UP"
```

> [!success] Ab jetzt
> Jeder Push auf `main` testet bei GitHub und rollt danach automatisch auf diese VM aus.

---

## Teil F – Alle Befehle einzeln (ohne Skripte)

> [!info] Wofür?
> Dasselbe, was `New-KursVM.ps1 -AdjustOnly` und `vm-erstkonfiguration.sh` machen – Schritt für Schritt zum Abtippen oder Nachvollziehen.

### F1 · Physische Größe ändern (Windows, PowerShell als Administrator)

Die **virtuelle Festplatte** (`.vhdx`) wird größer. Ubuntu sieht den Platz danach, **nutzt ihn aber noch nicht** → F2.

```powershell
$vm = "devops-vm-01"                                   # Name der VM im Hyper-V-Manager
Stop-VM -Name $vm                                      # VM muss AUS sein
$vhd = (Get-VMHardDiskDrive -VMName $vm).Path
Get-VHD -Path $vhd | Select-Object Path, @{n="GB";e={$_.Size/1GB}}   # aktuelle Größe
Resize-VHD -Path $vhd -SizeBytes 127GB                 # nur vergrößern, nie verkleinern
Set-VMProcessor -VMName $vm -Count 4
Set-VMMemory    -VMName $vm -DynamicMemoryEnabled $false -StartupBytes 8GB
Set-VM          -Name $vm -CheckpointType Disabled
Start-VM -Name $vm
```

> [!warning] Nicht neu installieren
> `Resize-VHD` ändert **nur die Größe**. Fragt Ubuntu danach wieder nach Sprache/Benutzer, wurde eine **neue** VM bzw. eine neue Platte gestartet – dann die alte `.vhdx` wieder einhängen statt neu einzurichten.

### F2 · Logische Größe ändern (in der VM)

Partition und Dateisystem auf die neue Plattengröße ausdehnen. **Ohne Neustart, Daten bleiben erhalten.**

```bash
lsblk                       # Platte (sda) z. B. 127G, Partition sda1 noch kleiner?
df -h /                     # aktuell nutzbarer Platz
findmnt -no SOURCE /        # /dev/sda1 → Fall A   |   /dev/mapper/... → Fall B (LVM)
sudo apt-get install -y cloud-guest-utils   # liefert growpart (meist schon da)
```

**Fall A – normale Partition** (Hyper-V-Schnellerstellung, Standard):

```bash
sudo growpart /dev/sda 1    # Partition 1 auf ganze Platte; "NOCHANGE" = schon voll
sudo resize2fs /dev/sda1    # ext4-Dateisystem vergrößern
df -h /                     # jetzt ca. 120G
```

**Fall B – LVM** (manuelle Ubuntu-Installation; Partitionsnummer mit `lsblk` prüfen, meist 3):

```bash
sudo growpart /dev/sda 3
sudo pvresize /dev/sda3
sudo lvextend -r -l +100%FREE /dev/mapper/ubuntu--vg-ubuntu--lv   # -r vergrößert das Dateisystem gleich mit
df -h /
```

### F3 · System aktualisieren, curl und git

```bash
sudo apt-get update
sudo apt-get -y full-upgrade
sudo apt-get install -y curl git ca-certificates
curl --version | head -1
git --version
git config --global user.name  "Vorname Nachname"
git config --global user.email "name@example.com"
```

### F4 · sudo ohne Passwort (für Runner und Ansible)

```bash
echo "$USER ALL=(ALL) NOPASSWD:ALL" | sudo tee /etc/sudoers.d/90-devops-training
sudo chmod 440 /etc/sudoers.d/90-devops-training
sudo visudo -c              # muss "parsed OK" melden
sudo -n true && echo OK     # ohne Passwortabfrage → OK
```

### F5 · Actions-Runner installieren, registrieren, als Dienst starten

Token aus **Settings → Actions → Runners → New self-hosted runner** (1 Stunde gültig).

```bash
mkdir -p ~/actions-runner && cd ~/actions-runner
VERSION=$(curl -fsSL https://api.github.com/repos/actions/runner/releases/latest | grep -oP '"tag_name": "v\K[^"]+')
echo $VERSION
curl -fsSL -o runner.tar.gz \
  "https://github.com/actions/runner/releases/download/v${VERSION}/actions-runner-linux-x64-${VERSION}.tar.gz"
tar xzf runner.tar.gz && rm runner.tar.gz
sudo ./bin/installdependencies.sh            # .NET-Abhängigkeiten (libicu usw.)

./config.sh --url https://github.com/<DEIN-NAME>/task-api-training \
            --token <TOKEN> \
            --name "$(hostname)" \
            --labels self-hosted,linux,x64 \
            --unattended --replace

sudo ./svc.sh install "$USER"                # Dienst läuft als DEIN Benutzer (nicht root!)
sudo ./svc.sh start
sudo ./svc.sh status                         # active (running)
```

> [!note] `./config.sh` **nie** mit `sudo` ausführen – der Runner verweigert root.

Runner später entfernen/neu registrieren:

```bash
cd ~/actions-runner
sudo ./svc.sh stop && sudo ./svc.sh uninstall
./config.sh remove --token <NEUER-TOKEN>
```

### F6 · Bootstrap, Neustart, Pipeline

Weiter mit **Teil E** (Bootstrap im Browser starten → `sudo reboot` → Kontrollen → „02 - Build, Test and Deploy“).

---

## Wenn es nicht klappt

| Fehler | Ursache | Lösung |
|---|---|---|
| `No space left on device` (Minikube) | Platte nicht vergrößert | Teil D2 erneut (ggf. vorher `-AdjustOnly`), dann `minikube delete`, Pipeline neu starten |
| Job bleibt **Queued** | Runner offline | `sudo ~/actions-runner/svc.sh start` |
| `permission denied … docker.sock` | kein Neustart nach dem Bootstrap | `sudo reboot` |
| `Http response code: NotFound` bei der Registrierung | Token abgelaufen | neuen Token holen, D2 wiederholen |
| „01 - Bootstrap“ nicht auswählbar | Actions aus oder `.github/workflows` fehlt | Teil C |
| `Permission denied: /root/.kube` oder `needrestart … does not exist` | alte `ansible/prepare-host.yml` im Repo | korrigierte Datei hochladen, Bootstrap erneut |
| Pods `0/1`, Log `Access denied` | Kennwort-Secret geändert | Secret zurücksetzen oder `kubectl delete namespace training` (**Daten weg**) |
