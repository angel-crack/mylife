#!/usr/bin/env bash
# One-time, on the server:  cd /home/deploy/mylife && ./create-db-user.sh
# Creates the `mylife` MongoDB user (readWrite on the mylife database only) with a
# random password and writes MONGO_URI into /home/deploy/mylife/.env. Prints no secrets.
set -euo pipefail
cd "$(dirname "$0")"

ROOT_ENV=/opt/negentropix/.env
get() { grep -E "^$1=" "$ROOT_ENV" | head -1 | cut -d= -f2- | sed 's/^"//; s/"$//'; }
ROOT_USER=$(get MONGO_ROOT_USER); ROOT_PASS=$(get MONGO_ROOT_PASSWORD)
PASS=$(openssl rand -hex 24)

# Credentials reach the container over stdin, so they never appear in the host's
# shell history or process list.
printf '%s\n%s\n%s\n' "$ROOT_USER" "$ROOT_PASS" "$PASS" | docker exec -i negentropix-mongo-1 bash -c '
  read -r U; read -r P; read -r NP
  mongosh --quiet -u "$U" -p "$P" --authenticationDatabase admin --eval "
    const d = db.getSiblingDB(\"mylife\");
    if (d.getUser(\"mylife\")) { d.updateUser(\"mylife\", {pwd: \"$NP\"}); print(\"password reset\"); }
    else { d.createUser({user: \"mylife\", pwd: \"$NP\", roles: [{role: \"readWrite\", db: \"mylife\"}]}); print(\"user created\"); }
  "'

touch .env && chmod 600 .env
[ -s .env ] && cp -p .env ".env.bak-$(date +%Y%m%d%H%M%S)"
grep -v '^MONGO_URI=' .env > .env.tmp || true
echo "MONGO_URI=mongodb://mylife:$PASS@mongo:27017/?authSource=mylife" >> .env.tmp
chmod --reference=.env .env.tmp && mv .env.tmp .env
echo "MONGO_URI written to /home/deploy/mylife/.env (length ${#PASS} password)"
