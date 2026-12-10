#!/usr/bin/env bash
# =====================================================================================
#  kurs-tools-installieren.sh – richtet eine Ubuntu-VM (22.04 oder 24.04) für den DevOps-Kurs ein
#
#  Installiert alles aus Tag 2 des Kurses plus VS Code:
#    Grundwerkzeuge, Docker + Compose, kubectl, Minikube, uv + Python 3.13, Ansible,
#    GitHub-CLI (gh), Visual Studio Code mit Erweiterungen
#  und vergrößert vorher die Partition auf die volle Plattengröße (z. B. 127 GB).
#
#  Aufruf als normaler Benutzer (NICHT mit sudo davor):
#      bash kurs-tools-installieren.sh
#  Optionen:
#      --sudo-ohne-passwort        sudo ohne Passwort (nötig für den GitHub-Runner, Tag 8)
#      --mirror http://IP:5000     Docker-Hub-Cache des Schulungsnetzes eintragen
#      --ohne-vscode               VS Code weglassen (z. B. auf Ubuntu Server ohne Desktop)
#
#  Das Skript darf mehrfach laufen: Was schon da ist, wird übersprungen.
# =====================================================================================
set -euo pipefail

UV_VERSION="0.11.32"
PYTHON_VERSION="3.13"
SUDO_OHNE_PASSWORT=0
MIRROR=""
VSCODE=1

while [[ $# -gt 0 ]]; do
  case "$1" in
    --sudo-ohne-passwort) SUDO_OHNE_PASSWORT=1 ;;
    --mirror) MIRROR="${2:?Adresse fehlt, z. B. --mirror http://192.168.1.10:5000}"; shift ;;
    --ohne-vscode) VSCODE=0 ;;
    -h|--help) sed -n '2,20p' "$0"; exit 0 ;;
    *) echo "Unbekannte Option: $1 (siehe --help)"; exit 2 ;;
  esac
  shift
done

blau()  { printf '\n\033[1;36m==> %s\033[0m\n' "$*"; }
gruen() { printf '    \033[32mOK\033[0m  %s\n' "$*"; }
gelb()  { printf '    \033[33m!!\033[0m  %s\n' "$*"; }
hat()   { command -v "$1" >/dev/null 2>&1; }

# ------------------------------------------------------------------ Vorprüfungen
if [[ $EUID -eq 0 ]]; then
  echo "Bitte als normaler Benutzer starten (ohne sudo). Das Skript fragt selbst nach sudo."; exit 1
fi
. /etc/os-release
case "${VERSION_ID}" in
  22.04|24.04) ;;
  *) gelb "Geschrieben für Ubuntu 22.04/24.04, hier läuft ${PRETTY_NAME}. Weiter in 5 Sekunden (Strg+C bricht ab)."
     sleep 5 ;;
esac
ARCH="$(dpkg --print-architecture)"            # amd64 oder arm64
[[ "$ARCH" == "amd64" ]] || gelb "Architektur $ARCH – das Skript ist für amd64 geschrieben."
blau "sudo-Passwort einmal eingeben"
sudo -v
# sudo-Sitzung am Leben halten, solange das Skript läuft
while true; do sudo -n true; sleep 50; kill -0 "$$" || exit; done 2>/dev/null &

export DEBIAN_FRONTEND=noninteractive
TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT

# ------------------------------------------------------------------ 1. Platte vergrößern
blau "1/9 Partition auf die volle Plattengröße vergrößern"
sudo apt-get update -qq
sudo apt-get install -y -qq cloud-guest-utils >/dev/null      # liefert growpart
ROOT_SRC="$(findmnt -no SOURCE /)"
ROOT_FS="$(findmnt -no FSTYPE /)"
vergroessere_partition() {        # $1 = Partition, z. B. /dev/sda1
  local part="$1" name disk nr
  name="$(basename "$part")"
  disk="/dev/$(lsblk -no PKNAME "$part")"
  nr="$(cat "/sys/class/block/$name/partition")"
  sudo growpart "$disk" "$nr" 2>&1 | grep -v NOCHANGE || true
}
if [[ "$ROOT_SRC" == /dev/mapper/* ]]; then
  # LVM (Ubuntu-Server-Installer): Partition → Physical Volume → Logical Volume
  PV="$(sudo pvs --noheadings -o pv_name | head -1 | tr -d ' ')"
  vergroessere_partition "$PV"
  sudo pvresize "$PV" >/dev/null
  if [[ "$(sudo vgs --noheadings --units g -o vg_free | tr -d ' g' | cut -d. -f1)" -gt 0 ]]; then
    sudo lvextend -r -l +100%FREE "$ROOT_SRC" >/dev/null
  fi
else
  # ohne LVM (Schnellerstellung): Partition und Dateisystem direkt
  vergroessere_partition "$ROOT_SRC"
  case "$ROOT_FS" in
    ext4) sudo resize2fs "$ROOT_SRC" >/dev/null 2>&1 || true ;;
    xfs)  sudo xfs_growfs / >/dev/null ;;
  esac
fi
gruen "$(df -h / | awk 'NR==2 {print "/ hat jetzt " $2 ", frei " $4}')"

# ------------------------------------------------------------------ 2. System + Grundwerkzeuge
blau "2/9 System aktualisieren und Grundwerkzeuge installieren"
sudo apt-get full-upgrade -y -qq
sudo apt-get install -y -qq \
  git curl wget jq unzip ca-certificates gnupg bash-completion \
  python3 python3-venv python3-apt openssl tree htop ncdu nano >/dev/null
gruen "git $(git --version | cut -d' ' -f3), curl, jq, tree, htop, ncdu"

# ------------------------------------------------------------------ 3. sudo ohne Passwort (optional)
if [[ $SUDO_OHNE_PASSWORT -eq 1 ]]; then
  blau "3/9 sudo ohne Passwort (Schulungs-VM)"
  echo "$USER ALL=(ALL) NOPASSWD: ALL" | sudo tee /etc/sudoers.d/90-devops-training >/dev/null
  sudo chmod 0440 /etc/sudoers.d/90-devops-training
  if sudo visudo -cf /etc/sudoers.d/90-devops-training >/dev/null; then
    gruen "/etc/sudoers.d/90-devops-training"
  else
    sudo rm -f /etc/sudoers.d/90-devops-training
    gelb "sudoers-Datei fehlerhaft – wieder entfernt"
  fi
else
  blau "3/9 sudo ohne Passwort – übersprungen (Option --sudo-ohne-passwort)"
fi

# ------------------------------------------------------------------ 4. Docker + Compose
blau "4/9 Docker und Docker Compose"
sudo apt-get install -y -qq docker.io >/dev/null
if apt-cache show docker-compose-v2 >/dev/null 2>&1; then
  sudo apt-get install -y -qq docker-compose-v2 >/dev/null      # Ubuntu-Paket (22.04 und 24.04)
elif ! docker compose version >/dev/null 2>&1; then
  # Rückfall: Compose-Plugin direkt von GitHub
  COMPOSE_ARCH="x86_64"; [[ "$ARCH" == "arm64" ]] && COMPOSE_ARCH="aarch64"
  sudo mkdir -p /usr/local/lib/docker/cli-plugins
  sudo curl -fsSL -o /usr/local/lib/docker/cli-plugins/docker-compose \
    "https://github.com/docker/compose/releases/latest/download/docker-compose-linux-${COMPOSE_ARCH}"
  sudo chmod 0755 /usr/local/lib/docker/cli-plugins/docker-compose
fi
sudo systemctl enable --now docker >/dev/null 2>&1
if ! id -nG "$USER" | grep -qw docker; then
  sudo usermod -aG docker "$USER"
  NEU_ANMELDEN=1
fi
if [[ -n "$MIRROR" ]]; then
  echo "{ \"registry-mirrors\": [\"$MIRROR\"] }" | sudo tee /etc/docker/daemon.json >/dev/null
  sudo systemctl restart docker
  gruen "Docker-Hub-Cache: $MIRROR"
fi
gruen "$(docker --version), $(docker compose version | head -1)"

# ------------------------------------------------------------------ 5. kubectl
blau "5/9 kubectl"
K8S="$(curl -fsSL https://dl.k8s.io/release/stable.txt)"
if hat kubectl && kubectl version --client 2>/dev/null | grep -q "$K8S"; then
  gruen "kubectl $K8S schon installiert"
else
  curl -fsSL -o "$TMP/kubectl" "https://dl.k8s.io/release/${K8S}/bin/linux/${ARCH}/kubectl"
  curl -fsSL -o "$TMP/kubectl.sha256" "https://dl.k8s.io/release/${K8S}/bin/linux/${ARCH}/kubectl.sha256"
  echo "$(cat "$TMP/kubectl.sha256")  $TMP/kubectl" | sha256sum --check --quiet
  sudo install -m 0755 "$TMP/kubectl" /usr/local/bin/kubectl
  gruen "kubectl $K8S"
fi

# ------------------------------------------------------------------ 6. Minikube
blau "6/9 Minikube"
if hat minikube; then
  gruen "$(minikube version --short) schon installiert"
else
  curl -fsSL -o "$TMP/minikube" "https://github.com/kubernetes/minikube/releases/latest/download/minikube-linux-${ARCH}"
  sudo install -m 0755 "$TMP/minikube" /usr/local/bin/minikube
  gruen "$(minikube version --short) (gestartet wird erst an Tag 5 – ohne sudo!)"
fi

# ------------------------------------------------------------------ 7. uv + Python 3.13
blau "7/9 uv $UV_VERSION und Python $PYTHON_VERSION"
if hat uv && uv --version | grep -q "$UV_VERSION"; then
  gruen "uv $UV_VERSION schon installiert"
else
  UV_ARCH="x86_64"; [[ "$ARCH" == "arm64" ]] && UV_ARCH="aarch64"
  curl -fsSL "https://github.com/astral-sh/uv/releases/download/${UV_VERSION}/uv-${UV_ARCH}-unknown-linux-gnu.tar.gz" \
    | sudo tar -xz -C /usr/local/bin --strip-components=1
  gruen "$(uv --version)"
fi
uv python install "$PYTHON_VERSION" >/dev/null 2>&1 || uv python install "$PYTHON_VERSION"   # ohne sudo – im Home
gruen "Python $(uv python find "$PYTHON_VERSION" | xargs -I{} {} --version | cut -d' ' -f2) für Projekte (System bleibt $(python3 --version | cut -d' ' -f2))"

# ------------------------------------------------------------------ 8. Ansible + GitHub-CLI
blau "8/9 Ansible und GitHub-CLI (gh)"
sudo apt-get install -y -qq ansible >/dev/null
# gh aus der offiziellen Paketquelle von GitHub – das Ubuntu-Paket ist (v. a. in 22.04) zu alt
if [[ ! -f /etc/apt/sources.list.d/github-cli.list ]]; then
  curl -fsSL https://cli.github.com/packages/githubcli-archive-keyring.gpg \
    | sudo tee /usr/share/keyrings/githubcli-archive-keyring.gpg >/dev/null
  sudo chmod 0644 /usr/share/keyrings/githubcli-archive-keyring.gpg
  echo "deb [arch=${ARCH} signed-by=/usr/share/keyrings/githubcli-archive-keyring.gpg] https://cli.github.com/packages stable main" \
    | sudo tee /etc/apt/sources.list.d/github-cli.list >/dev/null
  sudo apt-get update -qq
fi
sudo apt-get install -y -qq gh >/dev/null
gruen "$(ansible --version | head -1)"
if ansible-galaxy collection list 2>/dev/null | grep -q community.general; then
  gruen "Collection community.general vorhanden"
else
  gelb "community.general fehlt – nachinstallieren: ansible-galaxy collection install community.general"
fi
gruen "$(gh --version | head -1)  →  anmelden mit: gh auth login --web && gh auth setup-git"

# ------------------------------------------------------------------ 9. Visual Studio Code
if [[ $VSCODE -eq 1 ]]; then
  blau "9/9 Visual Studio Code"
  if ! hat code; then
    curl -fsSL https://packages.microsoft.com/keys/microsoft.asc \
      | gpg --dearmor | sudo tee /usr/share/keyrings/microsoft.gpg >/dev/null
    sudo chmod 0644 /usr/share/keyrings/microsoft.gpg
    echo "deb [arch=amd64,arm64,armhf signed-by=/usr/share/keyrings/microsoft.gpg] https://packages.microsoft.com/repos/code stable main" \
      | sudo tee /etc/apt/sources.list.d/vscode.list >/dev/null
    sudo apt-get update -qq
    sudo apt-get install -y -qq code >/dev/null
  fi
  gruen "VS Code $(code --version 2>/dev/null | head -1)"
  # Erweiterungen für den Kurs: Python, YAML (Kubernetes, Compose, Pipeline), Docker, Ansible
  for ext in ms-python.python charliermarsh.ruff redhat.vscode-yaml ms-azuretools.vscode-docker \
             redhat.ansible ms-kubernetes-tools.vscode-kubernetes-tools github.vscode-github-actions; do
    code --install-extension "$ext" --force >/dev/null 2>&1 && gruen "Erweiterung $ext" || gelb "Erweiterung $ext nicht installiert (später in VS Code nachholen)"
  done
  if [[ -z "${DISPLAY:-}${WAYLAND_DISPLAY:-}" ]]; then
    gelb "Kein Desktop erkannt – VS Code braucht eine grafische Oberfläche (Ubuntu Desktop / Schnellerstellung)."
  fi
else
  blau "9/9 VS Code – übersprungen (--ohne-vscode)"
fi

# ------------------------------------------------------------------ Zusammenfassung
blau "Bestandsaufnahme"
for t in git gh uv docker kubectl minikube ansible code; do
  printf '    %-10s %s\n' "$t" "$(command -v "$t" || echo FEHLT)"
done
df -h / | awk 'NR==2 {print "    Platte /   " $2 " gesamt, " $4 " frei"}'
free -h | awk '/^Mem/ {print "    RAM        " $2}'
echo "    CPUs       $(nproc)"

echo
if [[ "${NEU_ANMELDEN:-0}" -eq 1 ]]; then
  gelb "Du bist jetzt in der Gruppe 'docker'. Damit das gilt: ABMELDEN und neu ANMELDEN (oder: sudo reboot)."
  gelb "Danach testen: docker run --rm hello-world"
fi
echo "    Nächste Schritte: gh auth login --web && gh auth setup-git   (Anmeldung bei GitHub)"
echo "                      Minikube startet ihr an Tag 5:  minikube start --driver docker --cpus 4 --memory 4096"
