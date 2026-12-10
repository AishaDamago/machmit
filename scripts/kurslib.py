"""Gemeinsame Helfer für die Kursskripte – nur Python-Standardbibliothek.

Die Skripte laufen mit dem System-Python der VM (``python3``), ohne ``uv`` und ohne
zusätzliche Pakete. Jedes Skript zeigt jeden Befehl vor der Ausführung mit ``+`` an.
"""

import json
import os
import shlex
import subprocess
import sys
import urllib.error
import urllib.request
from pathlib import Path

PROJECT_DIR = Path(__file__).resolve().parent.parent


def env(name: str, default: str) -> str:
    """Wert einer Umgebungsvariablen oder Standardwert (wie ${NAME:-default} in Bash)."""
    return os.environ.get(name) or default


def run(
    *command: str,
    check: bool = True,
    capture: bool = False,
    input_text: str | None = None,
    extra_env: dict[str, str] | None = None,
    show: bool = True,
) -> subprocess.CompletedProcess[str]:
    """Befehl ausführen. Bei Fehler (Exit-Code ≠ 0) bricht das Skript ab, wenn check=True.

    ``show=False`` für Befehle mit Geheimnissen: Sie erscheinen dann nicht in der Ausgabe.
    """
    shown = shlex.join(command) if show else f"{command[0]} … (enthält Geheimnisse, ausgeblendet)"
    print("+", shown, flush=True)
    result = subprocess.run(  # noqa: S603 – Befehle stammen aus dem Skript, nicht vom Benutzer
        command,
        cwd=PROJECT_DIR,
        text=True,
        input=input_text,
        capture_output=capture,
        env={**os.environ, **(extra_env or {})},
        check=False,
    )
    if check and result.returncode != 0:
        if capture and show:
            print(result.stdout, result.stderr, sep="\n", file=sys.stderr)
        fail(f"Befehl fehlgeschlagen (Exit-Code {result.returncode}): {shown}")
    return result


def output(*command: str) -> str:
    """Ausgabe eines Befehls als Text (wie $(…) in Bash)."""
    return run(*command, capture=True).stdout.strip()


def fail(message: str, code: int = 1) -> None:
    print(f"FEHLER: {message}", file=sys.stderr)
    sys.exit(code)


def minikube_ip(profile: str | None = None) -> str:
    return output("minikube", "ip", "--profile", profile or env("MINIKUBE_PROFILE", "minikube"))


def http_json(method: str, url: str, body: dict | None = None, timeout: float = 10) -> object:
    """HTTP-Anfrage mit JSON. Wirft eine Ausnahme bei Status ≥ 400 (wie curl --fail)."""
    data = None if body is None else json.dumps(body).encode()
    request = urllib.request.Request(url, data=data, method=method)  # noqa: S310
    if data is not None:
        request.add_header("Content-Type", "application/json")
    with urllib.request.urlopen(request, timeout=timeout) as response:  # noqa: S310
        raw = response.read()
    return json.loads(raw) if raw else None


__all__ = [
    "PROJECT_DIR",
    "env",
    "fail",
    "http_json",
    "minikube_ip",
    "output",
    "run",
    "urllib",
]
