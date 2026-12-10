#!/usr/bin/env python3
"""Legt drei Demo-Aufgaben an.

Standard ist die Compose-API auf der VM. Für Minikube:
    BASE_URL="http://$(minikube ip):30081" ./scripts/seed-demo-data.py
"""

import os

from kurslib import http_json

BASE_URL = os.environ.get("BASE_URL") or "http://localhost:8080"

DEMO_TASKS = [
    (
        "CI/CD-Pipeline erklären",
        "GitHub Actions, Runner und Deployment im Unterricht zeigen",
        "HIGH",
        "2030-06-30",
    ),
    (
        "MariaDB-Persistenz demonstrieren",
        "Task anlegen, API-Pods neu starten und Daten abrufen",
        "MEDIUM",
        "2030-07-15",
    ),
    (
        "Kubernetes-Begriffe wiederholen",
        "Cluster, Node, Deployment, StatefulSet, Pod, Service",
        "LOW",
        "2030-08-01",
    ),
]

print(f"Erzeuge Demo-Daten über {BASE_URL} ...")
for title, description, priority, due_date in DEMO_TASKS:
    task = http_json(
        "POST",
        f"{BASE_URL}/api/tasks",
        {"title": title, "description": description, "priority": priority, "dueDate": due_date},
    )
    print(f"  #{task['id']}: {task['title']}")
print("Demo-Daten wurden angelegt.")
print(f"Abruf: curl -s '{BASE_URL}/api/tasks' | jq")
