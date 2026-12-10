# Laufzeit-Image der Task-API: schlankes Python 3.13 (Debian "slim"), kein Compiler, kein uv.
# Die Abhängigkeiten kommen aus requirements.txt – mit festen Versionen UND Prüfsummen
# (erzeugt aus uv.lock mit: uv export --no-dev --no-emit-project --no-header -o requirements.txt).
FROM python:3.13-slim

ARG APP_UID=10001
ARG APP_GID=10001

# Kein .pyc schreiben (Dateisystem ist im Betrieb schreibgeschützt), Logs sofort ausgeben.
ENV PYTHONDONTWRITEBYTECODE=1 \
    PYTHONUNBUFFERED=1 \
    PYTHONPATH=/app/src \
    PIP_NO_CACHE_DIR=1 \
    PIP_DISABLE_PIP_VERSION_CHECK=1

WORKDIR /app

# Feste numerische IDs erlauben Kubernetes, runAsNonRoot zuverlässig zu prüfen.
RUN groupadd --gid "${APP_GID}" appgroup \
    && useradd --uid "${APP_UID}" --gid "${APP_GID}" \
       --no-create-home --shell /usr/sbin/nologin appuser

# Erst die Abhängigkeiten, dann der Code: Ändert sich nur der Code, bleibt diese Schicht im Cache.
COPY requirements.txt .
RUN pip install --require-hashes --no-deps -r requirements.txt

COPY --chown=${APP_UID}:${APP_GID} src/ /app/src/

USER ${APP_UID}:${APP_GID}
EXPOSE 8080

CMD ["python", "-m", "task_api"]
