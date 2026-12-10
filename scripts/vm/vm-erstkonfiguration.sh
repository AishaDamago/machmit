#!/usr/bin/env bash
# =====================================================================================
#  vm-erstkonfiguration.sh – erste Einrichtung der Ubuntu-VM bis zum laufenden Runner
#
#  Macht in dieser Reihenfolge:
#    1. Partition auf die volle Plattengröße vergrößern (mit und ohne LVM)
#    2. System aktualisieren, curl und git installieren
#    3. sudo ohne Passwort für den aktuellen Benutzer (der Runner braucht das)
#    4. GitHub-Actions-Runner herunterladen, registrieren und als Dienst starten
#
#  Aufruf als normaler Benutzer (NICHT mit sudo davor):
#      bash vm-erstkonfiguration.sh --repo https://github.com/<NAME>/<REPO> --token <TOKEN>
#
#  Den Token gibt es in GitHub: Repo → Settings → Actions → Runners → New self-hosted runner
#  (die lange Zeichenkette nach "--token", gilt 1 Stunde).
#  Ohne --repo/--token macht das Skript nur die Schritte 1–3.
#
#  Danach in GitHub: Actions → "01 - Bootstrap Ubuntu VM" → Run workflow, dann sudo reboot.
#  Das Skript darf mehrfach laufen – Erledigtes wird übersprungen.
# =====================================================================================
set -euo pipefail

REPO_URL=""
TOKEN=""
RUNNER_DIR="$HOME/actions-runner"
while [[ $# -gt 0 ]]; do
  case "$1" in
    --repo)  REPO_URL="${2:?Repo-URL fehlt}"; shift ;;
    --token) TOKEN="${2:?Token fehlt}"; shift ;;
    -h|--help) sed -n '2,22p' "$0"; exit 0 ;;
    *) echo "Unbekannte Option: $1 (siehe --help)"; exit 2 ;;
  esac
  shift
done

blau()  { printf '\n\033[1;36m==> %s\033[0m\n' "$*"; }
gruen() { printf '    \033[32mOK\033[0m  %s\n' "$*"; }
gelb()  { printf '    \033[33m!!\033[0m  %s\n' "$*"; }

if [[ $EUID -eq 0 ]]; then
  echo "Bitte als normaler Benutzer starten (ohne sudo). Das Skript fragt selbst nach sudo."; exit 1
fi
blau "sudo-Passwort einmal eingeben"
sudo -v
export DEBIAN_FRONTEND=noninteractive

# ------------------------------------------------------------------ 1. Platte
blau "1/4 Partition auf die volle Plattengröße vergrößern"
sudo apt-get update -qq
sudo apt-get install -y -qq cloud-guest-utils >/dev/null
ROOT_SRC="$(findmnt -no SOURCE /)"
ROOT_FS="$(findmnt -no FSTYPE /)"
grow() {
  local part="$1" name disk nr
  name="$(basename "$(readlink -f "$part")")"
  disk="/dev/$(lsblk -no PKNAME "/dev/$name" | head -1)"
  nr="$(cat "/sys/class/block/$name/partition")"
  sudo growpart "$disk" "$nr" >/dev/null 2>&1 || true      # NOCHANGE = schon voll
}
if [[ "$ROOT_SRC" == /dev/mapper/* ]]; then
  PV="$(sudo pvs --noheadings -o pv_name | head -1 | tr -d ' ')"
  grow "$PV"
  sudo pvresize "$PV" >/dev/null
  sudo lvextend -r -l +100%FREE "$ROOT_SRC" >/dev/null 2>&1 || true
else
  grow "$ROOT_SRC"
  case "$ROOT_FS" in
    ext4) sudo resize2fs "$ROOT_SRC" >/dev/null 2>&1 || true ;;
    xfs)  sudo xfs_growfs / >/dev/null ;;
  esac
fi
SIZE_GB="$(df -BG --output=size / | tail -1 | tr -dc '0-9')"
gruen "/ hat jetzt ${SIZE_GB} GB"
if [[ "$SIZE_GB" -lt 60 ]]; then
  gelb "Weniger als 60 GB! Die virtuelle Platte ist noch klein: VM herunterfahren, unter Windows"
  gelb "  .\\New-KursVM.ps1 -VMName \"<VM-NAME>\" -AdjustOnly   ausführen, VM starten, dieses Skript erneut starten."
fi

# ------------------------------------------------------------------ 2. System, curl, git
blau "2/4 System aktualisieren, curl und git installieren (kann 5–15 min dauern)"
gelb "Meldungen wie 'snapd … static unit not running' sind normal."
sudo apt-get full-upgrade -y -qq
sudo apt-get install -y -qq curl git ca-certificates >/dev/null
gruen "$(curl --version | head -1 | cut -d' ' -f1-2), $(git --version)"

# ------------------------------------------------------------------ 3. sudo ohne Passwort
blau "3/4 sudo ohne Passwort für $USER"
SUDOERS=/etc/sudoers.d/90-devops-training
echo "$USER ALL=(ALL) NOPASSWD: ALL" | sudo tee "$SUDOERS" >/dev/null
sudo chmod 0440 "$SUDOERS"
if sudo visudo -cf "$SUDOERS" >/dev/null; then
  gruen "$SUDOERS"
else
  sudo rm -f "$SUDOERS"; echo "sudoers-Datei fehlerhaft – entfernt. Abbruch."; exit 1
fi

# ------------------------------------------------------------------ 4. Runner
blau "4/4 GitHub-Actions-Runner"
if [[ -z "$REPO_URL" || -z "$TOKEN" ]]; then
  gelb "Übersprungen – kein --repo/--token angegeben. Später:"
  gelb "  bash vm-erstkonfiguration.sh --repo https://github.com/<NAME>/<REPO> --token <TOKEN>"
  exit 0
fi
mkdir -p "$RUNNER_DIR" && cd "$RUNNER_DIR"
if [[ -f .runner ]]; then
  gruen "Runner ist schon registriert ($(grep -o '"agentName": *"[^"]*"' .runner | cut -d'"' -f4))"
else
  VERSION="$(curl -fsSL https://api.github.com/repos/actions/runner/releases/latest | grep -oP '"tag_name": "v\K[^"]+')"
  gruen "Runner-Version $VERSION"
  curl -fsSL -o runner.tar.gz \
    "https://github.com/actions/runner/releases/download/v${VERSION}/actions-runner-linux-x64-${VERSION}.tar.gz"
  tar xzf runner.tar.gz && rm runner.tar.gz
  sudo ./bin/installdependencies.sh >/dev/null
  ./config.sh --url "$REPO_URL" --token "$TOKEN" \
    --name "$(hostname)" --labels self-hosted,linux,x64 --unattended --replace
fi
if ! systemctl list-units --all 'actions.runner.*' --no-legend | grep -q actions.runner; then
  sudo ./svc.sh install "$USER" >/dev/null
fi
sudo ./svc.sh start >/dev/null 2>&1 || true
sleep 2
if systemctl is-active --quiet 'actions.runner.*'; then
  gruen "Runner läuft als Dienst – in GitHub sollte er jetzt 'Idle' sein"
else
  gelb "Runner-Dienst läuft nicht: sudo $RUNNER_DIR/svc.sh status"
fi

echo
gruen "Fertig. Jetzt in GitHub: Actions → '01 - Bootstrap Ubuntu VM' → Run workflow"
gruen "Wenn der Lauf grün ist:  sudo reboot   – danach: Actions → '02 - Build, Test and Deploy' → Run workflow"
