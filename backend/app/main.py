"""MyLife API (served at https://life.negentropix.app)."""

import logging
from contextlib import asynccontextmanager

from fastapi import FastAPI

from .auth import TokenVerifier
from .config import get_settings
from .db import connect, ensure_indexes
from .routers import catalog, categories, chat, debts, health, money, projects, reading, rules, transactions, wallets

logging.basicConfig(level=logging.INFO, format="%(levelname)s %(name)s: %(message)s")
log = logging.getLogger("mylife")


@asynccontextmanager
async def lifespan(app: FastAPI):
    settings = get_settings()
    client, db = await connect(settings.mongo_uri, settings.mongo_db)
    await ensure_indexes(db)
    app.state.db = db
    app.state.verifier = TokenVerifier(settings) if settings.auth_mode == "auth0" else None
    log.info(
        "Started (%s, auth=%s, db=%s, allowed=%d emails + %d subs)",
        settings.environment, settings.auth_mode, settings.mongo_db, len(settings.allowed_email_set), len(settings.allowed_sub_set),
    )
    yield
    await client.close()


def create_app() -> FastAPI:
    settings = get_settings()
    docs = None if settings.environment == "production" else "/docs"
    app = FastAPI(title="MyLife API", lifespan=lifespan, docs_url=docs, redoc_url=None, openapi_url=None if docs is None else "/openapi.json")
    app.include_router(health.router)
    app.include_router(transactions.router)
    app.include_router(categories.router)
    app.include_router(rules.router)
    app.include_router(money.router)
    app.include_router(money.fixed_router)
    app.include_router(projects.router)
    app.include_router(wallets.router)
    app.include_router(debts.people_router)
    app.include_router(debts.router)
    app.include_router(reading.reading_router)
    app.include_router(reading.habits_router)
    app.include_router(catalog.router)
    app.include_router(chat.router)
    return app


app = create_app()
