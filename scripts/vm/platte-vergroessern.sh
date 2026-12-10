#!/usr/bin/env bash
# Vergroessert die Partition mit "/" auf die volle Plattengroesse (mit und ohne LVM).
# Aufruf: bash platte-vergroessern.sh
set -euo pipefail
echo "== Vorher =="; lsblk -o NAME,SIZE,TYPE,MOUNTPOINTS; df -h /
sudo apt-get install -y -qq cloud-guest-utils >/dev/null
ROOT_SRC="$(findmnt -no SOURCE /)"; ROOT_FS="$(findmnt -no FSTYPE /)"
grow() {
  local part="$1" name disk nr
  name="$(basename "$(readlink -f "$part")")"
  disk="/dev/$(lsblk -no PKNAME "/dev/$name" | head -1)"
  nr="$(cat "/sys/class/block/$name/partition")"
  echo "== Partition $nr auf $disk vergroessern =="
  sudo growpart "$disk" "$nr" || echo "(growpart: nichts zu tun oder nicht moeglich)"
}
if [[ "$ROOT_SRC" == /dev/mapper/* ]]; then
  PV="$(sudo pvs --noheadings -o pv_name | head -1 | tr -d ' ')"
  grow "$PV"; sudo pvresize "$PV"
  sudo lvextend -r -l +100%FREE "$ROOT_SRC" || echo "(kein freier Platz mehr)"
else
  grow "$ROOT_SRC"
  case "$ROOT_FS" in
    ext4) sudo resize2fs "$ROOT_SRC" ;;
    xfs)  sudo xfs_growfs / ;;
    *)    echo "Dateisystem $ROOT_FS bitte von Hand vergroessern." ;;
  esac
fi
echo "== Nachher =="; lsblk -o NAME,SIZE,TYPE,MOUNTPOINTS; df -h /
