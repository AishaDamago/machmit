#!/usr/bin/env python3
"""Legt das Kubernetes-Secret für die Datenbank an – aber nur, wenn es noch fehlt.

Ein vorhandenes Secret wird nie überschrieben: MariaDB übernimmt Kennwörter nur beim
allerersten Start. Ein neues Kennwort im Secret würde die API aussperren.
"""

import secrets

from kurslib import env, run

NAMESPACE = env("K8S_NAMESPACE", "training")
SECRET_NAME = "task-api-database"

exists = run(
    "kubectl", "get", "secret", SECRET_NAME, "--namespace", NAMESPACE, check=False, capture=True
)
if exists.returncode == 0:
    print(f"Secret {SECRET_NAME} existiert bereits und bleibt unverändert.")
    raise SystemExit(0)

# Hex-Zeichen vermeiden Sonderfälle in Shell, YAML und URLs.
password = env("DB_PASSWORD", secrets.token_hex(32))
root_password = env("DB_ROOT_PASSWORD", secrets.token_hex(40))
manifest = run(
    "kubectl",
    "create",
    "secret",
    "generic",
    SECRET_NAME,
    "--namespace",
    NAMESPACE,
    f"--from-literal=database-name={env('DB_NAME', 'taskdb')}",
    f"--from-literal=database-user={env('DB_USER', 'taskapp')}",
    f"--from-literal=database-password={password}",
    f"--from-literal=database-root-password={root_password}",
    "--dry-run=client",
    "--output=yaml",
    capture=True,
    show=False,
).stdout
run("kubectl", "apply", "--filename", "-", input_text=manifest, capture=True)
print(f"Secret {SECRET_NAME} wurde erstellt. Kennwörter werden nicht ausgegeben.")
