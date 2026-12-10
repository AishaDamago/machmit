#!/usr/bin/env python3
"""Smoke-Test: legt eine Aufgabe an, liest, erledigt und löscht sie wieder.

Läuft in jeder Pipeline am Ende des Deploy-Jobs. Exit-Code 0 = alles gut.
Ziel: BASE_URL (Standard: NodePort der Minikube-VM).
"""

import os
import sys

from kurslib import http_json, minikube_ip

BASE_URL = os.environ.get("BASE_URL") or f"http://{minikube_ip()}:30081"


def main() -> int:
    task = http_json(
        "POST",
        f"{BASE_URL}/api/tasks",
        {
            "title": "Pipeline-Smoke-Test",
            "description": "Automatisch erzeugt",
            "priority": "MEDIUM",
            "dueDate": "2030-12-31",
        },
    )
    task_id = task["id"]
    print("angelegt:", task)
    print("gelesen: ", http_json("GET", f"{BASE_URL}/api/tasks/{task_id}"))
    done = http_json("PATCH", f"{BASE_URL}/api/tasks/{task_id}/completion", {"completed": True})
    if done["completed"] is not True:
        print("FEHLER: Aufgabe wurde nicht als erledigt markiert", file=sys.stderr)
        return 1
    http_json("DELETE", f"{BASE_URL}/api/tasks/{task_id}")
    print("Smoke-Test erfolgreich.")
    return 0


if __name__ == "__main__":
    sys.exit(main())
