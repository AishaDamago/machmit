"""Tests für das Frontend unter /app/: wird ausgeliefert, mit passender Sicherheits-Policy."""

from fastapi.testclient import TestClient


def test_start_page_redirects_to_frontend(client: TestClient) -> None:
    response = client.get("/", follow_redirects=False)

    assert response.status_code == 307
    assert response.headers["Location"] == "/app/"


def test_frontend_files_are_served(client: TestClient) -> None:
    page = client.get("/app/")
    script = client.get("/app/app.js")
    style = client.get("/app/style.css")

    assert page.status_code == 200
    assert "text/html" in page.headers["Content-Type"]
    assert '<script src="app.js">' in page.text
    assert script.status_code == 200
    assert "/api/tasks" in script.text
    assert style.status_code == 200


def test_frontend_allows_only_own_scripts(client: TestClient) -> None:
    csp = client.get("/app/").headers["Content-Security-Policy"]

    assert "script-src 'self'" in csp
    assert "connect-src 'self'" in csp
    assert "unsafe-inline" not in csp
    assert "frame-ancestors 'none'" in csp


def test_api_keeps_strict_policy(client: TestClient) -> None:
    csp = client.get("/api/tasks").headers["Content-Security-Policy"]

    assert csp == "default-src 'none'; frame-ancestors 'none'"
