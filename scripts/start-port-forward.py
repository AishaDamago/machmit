#!/usr/bin/env python3
"""Temporäres Port-Forwarding: VM-Port 8081 -> Kubernetes-Service task-api:8080.

Läuft nur, solange dieses Terminal offen ist (Strg+C beendet es).
"""

import os

from kurslib import env

NAMESPACE = env("K8S_NAMESPACE", "training")
ADDRESS = env("BIND_ADDRESS", "0.0.0.0")  # noqa: S104 – bewusst für Zugriff aus dem Netz
PORT = env("HOST_PORT", "8081")

print(f"Port-Forwarding: VM-Port {PORT} -> Service task-api:8080 (Strg+C beendet)")
os.execvp(
    "kubectl",
    [
        "kubectl",
        "port-forward",
        "--namespace",
        NAMESPACE,  # noqa: S606
        "--address",
        ADDRESS,
        "service/task-api",
        f"{PORT}:8080",
    ],
)
