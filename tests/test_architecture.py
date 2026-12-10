"""Architekturtest: Halten sich die Pakete an die Schichtenregeln?

Der Test liest jede Python-Datei unter ``src/task_api`` und sammelt ihre ``import``-Zeilen
(mit dem Modul ``ast``, ohne den Code auszuführen). Verletzt eine Datei eine Regel,
wird der Test rot und nennt Datei, Zeile und Grund.

    api ──► service ──► domain ◄── database
                 config (steckt alles zusammen)
"""

import ast
from dataclasses import dataclass
from pathlib import Path

import pytest

SOURCE = Path(__file__).resolve().parents[1] / "src" / "task_api"


@dataclass(frozen=True)
class Import:
    file: str
    line: int
    module: str


def imports_of(package: str) -> list[Import]:
    """Alle Importe aller Dateien eines Pakets (z. B. ``domain``)."""
    found = []
    for path in sorted((SOURCE / package).rglob("*.py")):
        tree = ast.parse(path.read_text(encoding="utf-8"), filename=str(path))
        for node in ast.walk(tree):
            if isinstance(node, ast.Import):
                names = [alias.name for alias in node.names]
            elif isinstance(node, ast.ImportFrom) and node.module and node.level == 0:
                names = [node.module]
            else:
                continue
            for name in names:
                found.append(Import(str(path.relative_to(SOURCE.parent)), node.lineno, name))
    return found


def violations(package: str, forbidden: list[str]) -> list[str]:
    return [
        f"{imp.file}:{imp.line} importiert {imp.module}"
        for imp in imports_of(package)
        if any(imp.module == f or imp.module.startswith(f + ".") for f in forbidden)
    ]


def check(package: str, forbidden: list[str], because: str) -> None:
    found = violations(package, forbidden)
    if found:
        pytest.fail(
            f"Architekturregel verletzt – {because}:\n  " + "\n  ".join(found), pytrace=False
        )


TECHNIK = ["fastapi", "starlette", "sqlalchemy", "alembic", "pymysql", "pydantic", "uvicorn"]


def test_domain_haengt_von_nichts_ab() -> None:
    check(
        "domain",
        ["task_api.service", "task_api.database", "task_api.api", "task_api.config", *TECHNIK],
        "das Fachmodell soll ohne Technik und ohne andere Schichten auskommen",
    )


def test_service_kennt_keine_technik() -> None:
    check(
        "service",
        ["task_api.database", "task_api.api", "task_api.config", *TECHNIK],
        "die Fachlogik soll weder HTTP noch Datenbank kennen",
    )


def test_api_greift_nicht_auf_die_datenbank_zu() -> None:
    check(
        "api",
        ["task_api.database", "sqlalchemy", "alembic", "pymysql"],
        "Router sollen nur über den Service arbeiten",
    )


@pytest.mark.parametrize("package", ["domain", "service", "api", "config"])
def test_nur_der_adapter_kennt_sqlalchemy(package: str) -> None:
    check(
        package,
        ["sqlalchemy", "alembic", "pymysql"],
        "nur das Paket database darf SQLAlchemy, Alembic und den Treiber benutzen",
    )
