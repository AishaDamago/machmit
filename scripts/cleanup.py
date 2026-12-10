#!/usr/bin/env python3
"""Räumt die API aus Kubernetes ab. MariaDB und ihre Daten bleiben erhalten.

Nur mit DELETE_DATA=true wird der ganze Namespace inklusive Datenbank gelöscht.
"""

from kurslib import env, run

NAMESPACE = env("K8S_NAMESPACE", "training")

if env("DELETE_DATA", "false") == "true":
    print("Namespace inklusive MariaDB-PVC und Daten wird gelöscht.")
    run("kubectl", "delete", "namespace", NAMESPACE, "--ignore-not-found=true")
else:
    print("API-Ressourcen werden entfernt; MariaDB und Daten bleiben bestehen.")
    run(
        "kubectl",
        "delete",
        "deployment/task-api",
        "service/task-api",
        "poddisruptionbudget/task-api",
        "configmap/task-api-config",
        "--namespace",
        NAMESPACE,
        "--ignore-not-found=true",
    )
print("Minikube wurde nicht gelöscht.")
