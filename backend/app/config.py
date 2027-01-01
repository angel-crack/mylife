"""Runtime configuration, read from environment variables (and `.env` in development)."""

from functools import lru_cache
from typing import Literal

from pydantic import model_validator
from pydantic_settings import BaseSettings, SettingsConfigDict


class Settings(BaseSettings):
    model_config = SettingsConfigDict(env_file=".env", extra="ignore")

    environment: Literal["development", "test", "production"] = "development"

    # --- MongoDB ---
    mongo_uri: str = "mongodb://localhost:27017/?directConnection=true"
    mongo_db: str = "mylife"

    # --- Authentication ---
    # "auth0": verify Auth0 access tokens (always in production).
    # "dev": trust the X-Dev-User header (local development and tests only).
    auth_mode: Literal["auth0", "dev"] = "auth0"
    auth0_domain: str = ""
    auth0_issuer: str = ""  # defaults to https://<auth0_domain>/
    auth0_audience: str = "https://life.negentropix.app"
    # Custom claim added by the tenant's `add-email-claim` Action.
    auth0_email_claim: str = "https://negentropix.app/email"
    dev_user_email: str = ""
    # Comma-separated emails allowed to use the API. The Auth0 tenant is shared with
    # Negentropix, so other people there must not be able to store data here.
    allowed_emails: str = ""
    # Comma-separated Auth0 user ids (`sub`) allowed too. Every token carries the
    # sub, so this works even when the email claim is missing.
    allowed_subs: str = ""

    # Bank messages carry local wall-clock times without a zone.
    default_timezone: str = "America/Bogota"
    default_currency: str = "COP"
    # Same amount from the same sender within this many seconds → "possible duplicate".
    duplicate_suspect_seconds: int = 15

    # --- Chat about your money (Claude) ---
    # Empty: the chat is off and the app says so.
    anthropic_api_key: str = ""
    ai_chat_model: str = "claude-sonnet-5-6"
    ai_chat_effort: Literal["low", "medium", "high"] = "medium"
    ai_daily_questions: int = 60
    # No more questions once this much was spent in a calendar month (US dollars).
    ai_monthly_usd: float = 5.0

    @property
    def allowed_email_set(self) -> set[str]:
        return {e.strip().lower() for e in self.allowed_emails.split(",") if e.strip()}

    @property
    def allowed_sub_set(self) -> set[str]:
        return {s.strip() for s in self.allowed_subs.split(",") if s.strip()}

    @property
    def allowlist_enabled(self) -> bool:
        return bool(self.allowed_email_set or self.allowed_sub_set)

    @model_validator(mode="after")
    def _check(self) -> "Settings":
        if self.environment == "production" and self.auth_mode != "auth0":
            raise ValueError("AUTH_MODE must be 'auth0' in production")
        if self.environment == "production" and not self.allowlist_enabled:
            raise ValueError("ALLOWED_EMAILS or ALLOWED_SUBS is required in production")
        if self.auth_mode == "auth0" and not self.auth0_domain:
            raise ValueError("AUTH0_DOMAIN is required when AUTH_MODE=auth0")
        if self.auth_mode == "auth0" and not self.auth0_issuer:
            self.auth0_issuer = f"https://{self.auth0_domain}/"
        return self


@lru_cache
def get_settings() -> Settings:
    return Settings()
