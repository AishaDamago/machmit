# Spätere Authentifizierung ergänzen

Die Schulungsversion besitzt bewusst keine Anmeldung. Die Struktur ist so gewählt, dass eine Anmeldung später ergänzt werden kann, ohne Router oder Fachlogik umzubauen: FastAPI prüft Zugangsdaten über **Abhängigkeiten** (`Depends`), die man an einzelne Router hängt.

## Empfohlene Ausbaustufen

1. **API-Key-Demo** für einen kurzen Unterrichtsblock (Header `X-API-Key`, Wert aus einem Kubernetes-Secret).
2. **JWT/OAuth2** (Bearer-Token von einem Identity-Provider wie Keycloak) für eine realistischere Demo.
3. Rechte wie `tasks.read` und `tasks.write` je Endpunkt prüfen.

## Beispiel: API-Key als Abhängigkeit

```python
# src/task_api/api/security.py
import secrets
from typing import Annotated

from fastapi import Depends, HTTPException, Request, Security
from fastapi.security import APIKeyHeader

api_key_header = APIKeyHeader(name="X-API-Key", auto_error=False)


def require_api_key(request: Request, key: Annotated[str | None, Security(api_key_header)]) -> None:
    expected = request.app.state.api_key  # kommt aus Settings / Secret
    if key is None or not secrets.compare_digest(key, expected):
        raise HTTPException(status_code=401, detail="API-Key fehlt oder ist falsch")


# in api/tasks.py:
# router = APIRouter(prefix="/api/tasks", dependencies=[Depends(require_api_key)])
```

Für JWT gibt es `fastapi.security.OAuth2PasswordBearer` bzw. `HTTPBearer`; das Token prüft eine Bibliothek wie `pyjwt` gegen den öffentlichen Schlüssel des Identity-Providers.

## Wichtige Sicherheitsregeln

- Schlüssel und Tokens nie ins Repository committen.
- Secrets über Kubernetes Secrets oder einen Secret Store bereitstellen.
- Vergleiche von Geheimnissen mit `secrets.compare_digest` (zeitkonstant).
- In Produktion HTTPS erzwingen (z. B. über einen Ingress mit Zertifikat; in dieser Kursfassung nicht umgesetzt).
- `/health/live`, `/health/ready` und `/api/health` ohne Anmeldung lassen (Probes).
- Zugriffsrechte nach dem Least-Privilege-Prinzip vergeben und separat testen.
