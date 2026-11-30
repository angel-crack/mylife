"""Authentication: who is calling.

Auth0 issues the access token; we only verify it (signature, issuer, audience,
expiry) and then check the caller against ALLOWED_EMAILS. All data is keyed by
the Auth0 subject (`sub`).
"""

from dataclasses import dataclass
from typing import Annotated

import jwt
from fastapi import Depends, Header, HTTPException, Request, status
from starlette.concurrency import run_in_threadpool

from .config import Settings, get_settings


@dataclass(frozen=True)
class Principal:
    sub: str
    email: str | None


def _unauthorized(detail: str) -> HTTPException:
    return HTTPException(status.HTTP_401_UNAUTHORIZED, detail=detail, headers={"WWW-Authenticate": "Bearer"})


class TokenVerifier:
    """Verifies RS256 access tokens against the tenant's JWKS (keys are cached)."""

    def __init__(self, settings: Settings):
        self._settings = settings
        self._jwks = jwt.PyJWKClient(f"https://{settings.auth0_domain}/.well-known/jwks.json", cache_keys=True, lifespan=3600)

    def verify(self, token: str) -> Principal:
        try:
            key = self._jwks.get_signing_key_from_jwt(token).key
            claims = jwt.decode(
                token,
                key,
                algorithms=["RS256"],
                audience=self._settings.auth0_audience,
                issuer=self._settings.auth0_issuer,
                leeway=30,
                options={"require": ["exp", "iat", "sub", "aud", "iss"]},
            )
        except jwt.PyJWTError as exc:
            raise _unauthorized("Invalid or expired token") from exc
        email = claims.get(self._settings.auth0_email_claim)
        return Principal(sub=claims["sub"], email=email.lower() if isinstance(email, str) else None)


async def get_principal(
    request: Request,
    settings: Annotated[Settings, Depends(get_settings)],
    authorization: Annotated[str | None, Header()] = None,
    x_dev_user: Annotated[str | None, Header()] = None,
) -> Principal:
    if settings.auth_mode == "dev":
        # Development only (config refuses this mode in production).
        email = (x_dev_user or settings.dev_user_email).strip().lower()
        if not email:
            raise _unauthorized("Dev mode: send X-Dev-User or set DEV_USER_EMAIL")
        principal = Principal(sub=f"dev|{email}", email=email)
    else:
        if not authorization or not authorization.lower().startswith("bearer "):
            raise _unauthorized("Missing bearer token")
        verifier: TokenVerifier = request.app.state.verifier
        # PyJWKClient fetches keys over HTTP synchronously: keep it off the event loop.
        principal = await run_in_threadpool(verifier.verify, authorization.split(" ", 1)[1].strip())

    allowed = settings.allowed_email_set
    if allowed and principal.email not in allowed:
        raise HTTPException(status.HTTP_403_FORBIDDEN, detail="This account can't use MyLife")
    return principal


CurrentPrincipal = Annotated[Principal, Depends(get_principal)]
