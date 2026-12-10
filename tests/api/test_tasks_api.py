"""Tests der HTTP-Schnittstelle: Statuscodes, JSON-Felder, Header."""

from fastapi.testclient import TestClient


def create_task(client: TestClient, **fields: object) -> dict:
    body = {"title": "API testen", "priority": "HIGH", "dueDate": "2030-12-31", **fields}
    response = client.post("/api/tasks", json=body)
    assert response.status_code == 201, response.text
    return response.json()


def test_create_returns_201_with_location(client: TestClient) -> None:
    response = client.post("/api/tasks", json={"title": "Neu", "priority": "LOW"})

    assert response.status_code == 201
    assert response.headers["Location"] == f"/api/tasks/{response.json()['id']}"
    assert response.json()["completed"] is False


def test_json_uses_camel_case(client: TestClient) -> None:
    task = create_task(client)

    assert {"dueDate", "createdAt", "updatedAt"} <= task.keys()


def test_get_list_and_single_task(client: TestClient) -> None:
    task = create_task(client)

    assert client.get("/api/tasks").json()[0]["id"] == task["id"]
    assert client.get(f"/api/tasks/{task['id']}").json()["title"] == "API testen"


def test_update_and_complete(client: TestClient) -> None:
    task = create_task(client)

    updated = client.put(
        f"/api/tasks/{task['id']}", json={"title": "Geändert", "priority": "MEDIUM"}
    )
    completed = client.patch(f"/api/tasks/{task['id']}/completion", json={"completed": True})

    assert updated.json()["title"] == "Geändert"
    assert completed.json()["completed"] is True


def test_delete_returns_204_and_task_is_gone(client: TestClient) -> None:
    task = create_task(client)

    assert client.delete(f"/api/tasks/{task['id']}").status_code == 204
    assert client.get(f"/api/tasks/{task['id']}").status_code == 404


def test_unknown_task_returns_problem_json(client: TestClient) -> None:
    response = client.get("/api/tasks/999")

    assert response.status_code == 404
    assert response.headers["content-type"].startswith("application/problem+json")
    assert response.json()["instance"] == "/api/tasks/999"


def test_empty_title_is_rejected(client: TestClient) -> None:
    response = client.post("/api/tasks", json={"title": "", "priority": "LOW"})

    assert response.status_code == 422


def test_security_headers_and_request_id(client: TestClient) -> None:
    response = client.get("/health/live", headers={"X-Request-ID": "kurs-42"})

    assert response.headers["X-Request-ID"] == "kurs-42"
    assert response.headers["X-Content-Type-Options"] == "nosniff"


def test_docs_page_gets_relaxed_csp(client: TestClient) -> None:
    api = client.get("/health/live").headers["Content-Security-Policy"]
    docs = client.get("/docs").headers["Content-Security-Policy"]

    assert api == "default-src 'none'; frame-ancestors 'none'"
    assert "cdn.jsdelivr.net" in docs


def test_invalid_request_id_is_replaced(client: TestClient) -> None:
    response = client.get("/health/live", headers={"X-Request-ID": "mit leerzeichen"})

    assert response.headers["X-Request-ID"] != "mit leerzeichen"


def test_health_endpoints(client: TestClient) -> None:
    assert client.get("/api/health").json()["database"] == "UP"
    assert client.get("/health/live").json() == {"status": "UP"}
    assert client.get("/health/ready").status_code == 200
