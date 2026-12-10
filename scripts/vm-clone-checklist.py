#!/usr/bin/env python3
"""Checkliste nach dem Kopieren einer Kurs-VM (nur Ausgabe, ändert nichts)."""

print("""CHECKLISTE NACH DEM KOPIEREN DER VM

1. Hostname und Netzwerk prüfen:       hostnamectl ; ip address
2. GitHub-Runner nicht doppelt registriert lassen:
   auf der Kopie alten Runner-Dienst stoppen/entfernen und neu registrieren.
3. Docker prüfen:                       docker ps
4. Minikube prüfen:                     minikube status
   nur falls gestoppt:                  minikube start --driver=docker
5. Kubernetes-Kontext prüfen:           kubectl config current-context ; kubectl get nodes
6. Repository außerhalb von actions-runner/_work klonen.
7. ./scripts/preflight.py ausführen.""")
