"""Verbindung zur Datenbank (Engine) und Sitzungen (Sessions)."""

from sqlalchemy import Engine, create_engine, text
from sqlalchemy.engine import URL
from sqlalchemy.orm import Session, sessionmaker


def create_db_engine(
    host: str,
    port: int,
    name: str,
    username: str,
    password: str,
    pool_size: int = 10,
) -> Engine:
    url = URL.create(
        "mysql+pymysql",
        username=username,
        password=password,
        host=host,
        port=port,
        database=name,
        query={"charset": "utf8mb4"},
    )
    return create_engine(
        url,
        pool_size=pool_size,
        max_overflow=0,
        pool_pre_ping=True,  # tote Verbindungen (z. B. nach DB-Neustart) erkennen
        pool_recycle=1700,
        pool_timeout=5,
        connect_args={"connect_timeout": 5},
    )


def create_session_factory(engine: Engine) -> sessionmaker[Session]:
    return sessionmaker(bind=engine, expire_on_commit=False)


def ping_database(engine: Engine) -> None:
    """Kurze Prüfung mit ``SELECT 1``. Wirft eine Ausnahme, wenn die Datenbank nicht antwortet."""
    with engine.connect() as connection:
        connection.execute(text("SELECT 1")).scalar_one()
