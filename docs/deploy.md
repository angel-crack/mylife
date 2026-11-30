# Deploying the MyLife API

The API runs on the Negentropix EC2 server at **https://life.negentropix.app**.

It shares the following with Negentropix:
- Caddy: the HTTPS certificate and routing.
- MongoDB: a separate `mylife` database with its own user.
- The Auth0 tenant: the "MyLife API" API and the "MyLife iOS" Native app.

MyLife is its own compose project in `/home/deploy/mylife` (the deploy user can't create folders under `/opt` without sudo), so Negentropix deploys never touch it.

```
Cloudflare DNS  life.negentropix.app  A  77.112.136.174  (DNS only)
        │
negentropix-web-1 (Caddy)  ── life.negentropix.app ──►  mylife-api:8000
        │                                                     │
        └── network negentropix_default ──────────────► negentropix-mongo-1 (db "mylife")
```

## One-time setup

1. **DNS:** an A record `life` pointing to `77.112.136.174`, set to DNS only. (Done.)

2. **Auth0:** the "MyLife API" API, with identifier `https://life.negentropix.app` and offline access on, and the "MyLife iOS" Native app. (Done.)

3. **GitHub:**
   1. Create the repository and push.
   2. Under *Settings → Environments*, create **production** with these secrets: `DEPLOY_SSH_KEY`, `DEPLOY_KNOWN_HOSTS`, `DEPLOY_HOST`. They have the same values as in the Negentropix repo.
   3. Add the repository variable `DEPLOY_ENABLED=true`.

4. **Server folder.** It lives in the deploy user's home, so no sudo is needed.
   ```bash
   ssh deploy@77.112.136.174 'mkdir -p ~/mylife/backups && chmod 700 ~/mylife'
   scp infra/prod/{docker-compose.yml,deploy.sh,backup.sh,create-db-user.sh} deploy@77.112.136.174:/home/deploy/mylife/
   ```

5. **Database user.** This writes `MONGO_URI` into `/home/deploy/mylife/.env` and prints no secrets.
   ```bash
   ssh deploy@77.112.136.174 'cd /home/deploy/mylife && chmod +x *.sh && ./create-db-user.sh'
   ```

6. **Remaining `.env` values.** Fill them in from `infra/prod/.env.example`:
   - `AUTH0_DOMAIN`
   - `AUTH0_AUDIENCE`
   - `ALLOWED_EMAILS`: your sign-in email. It's required in production. Other people in the shared tenant get a 403.
   - optionally the R2 backup values.

7. **Caddy.** Add `infra/prod/Caddyfile.snippet` to **the Negentropix repo's** `infra/prod/Caddyfile` and push that repo. Its CI copies the Caddyfile to the server.

   Reload Caddy afterwards with `docker exec negentropix-web-1 caddy reload --config /etc/caddy/Caddyfile`. Caddy gets the certificate on the first request.

8. **First deploy:** push to `main`. The workflow runs the tests, builds the ARM64 image, pushes it to GHCR and runs `deploy.sh`.

9. **Backups.** Add a cron entry as the `deploy` user:
   `30 3 * * * /home/deploy/mylife/backup.sh >> /home/deploy/mylife/backups/backup.log 2>&1`

## Checks

```bash
curl -s https://life.negentropix.app/health          # {"ok":true}
ssh deploy@77.112.136.174 'cd /home/deploy/mylife && cat .deployed-tag && docker compose logs --since 5m mylife-api | grep "Started ("'
```

**Rolling back:** `IMAGE_TAG=<older sha> ./deploy.sh` in `/home/deploy/mylife`.

## Local development

```bash
cd backend
python3.13 -m venv .venv && .venv/bin/pip install -r requirements-dev.txt
TEST_MONGO_URI="mongodb://localhost:27018/?directConnection=true" .venv/bin/python -m pytest -q
cp .env.example .env && .venv/bin/uvicorn app.main:app --reload --port 8019   # dev auth: X-Dev-User header
```

## iPhone: Shortcuts automations

Create one automation per sender in the **Shortcuts → Automation** tab.

**SMS** (Bancolombia, Banco de Occidente):
1. Tap **+ → Message**.
2. Set *Sender* to the bank's number. Optionally set *Message Contains* to "Compraste", "Pagaste", "Transferiste" or "compra".
3. Choose **Run Immediately**.
4. Add the action **Report Transaction** (MyLife):
   - *Message*: Shortcut Input → **Content**
   - *Channel*: SMS
   - *Sender*: Shortcut Input → **Sender** (optional)

**Email** (only Apple Mail can trigger automations):
1. Tap **+ → Email**.
2. Set *Sender* to the bank's address.
3. Choose **Run Immediately**.
4. Add **Report Transaction**:
   - *Message*: Shortcut Input → **Body**
   - *Channel*: Email

**How the server handles what arrives:**
- **Verification codes:** messages that look like codes (clave, código, OTP) are refused and never stored.
- **Unknown formats:** messages no parser recognizes are stored as *Needs review* in the Money tab, so a parser can be added for them.
- **Duplicates:** the same charge reported by both SMS and email is stored once (same amount and card within ±10 minutes).
