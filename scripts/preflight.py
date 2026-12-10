#!/usr/bin/env python3
"""Vorabcheck vor jedem lokalen Deployment.

Prüft die Werkzeuge und ruft dann das Ansible-Playbook auf, das Minikube bei Bedarf startet.
"""

import shutil

from kurslib import env, fail, run

PROFILE = env("MINIKUBE_PROFILE", "minikube")
INVENTORY = env("ANSIBLE_INVENTORY", "ansible/inventory.ini")
PLAYBOOK = env("ANSIBLE_PLAYBOOK", "ansible/playbook.yml")
REQUIRED = [
    "git",
    "uv",
    "docker",
    "kubectl",
    "minikube",
    "curl",
    "openssl",
    "jq",
    "ansible-playbook",
]

missing = [name for name in REQUIRED if shutil.which(name) is None]
if missing:
    fail(f"Es fehlen: {', '.join(missing)}. Starte zuerst den Workflow '01 - Bootstrap Ubuntu VM'.")

run("docker", "info", capture=True)
run("ansible-playbook", "--inventory", INVENTORY, PLAYBOOK, "--syntax-check")
run(
    "ansible-playbook",
    "--inventory",
    INVENTORY,
    PLAYBOOK,
    "--extra-vars",
    f"minikube_profile={PROFILE}",
)
print("Umgebung ist einsatzbereit.")
