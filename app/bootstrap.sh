#!/bin/bash
# Starts or updates the stack on the VM. Safe to run again.
# Usage: sudo MYSQL_BIND=127.0.0.1 ./bootstrap.sh
set -euo pipefail
cd "$(dirname "$0")"
umask 077

if [ ! -f .env ]; then
    cat > .env <<ENV
MYSQL_ROOT_PASSWORD=$(openssl rand -hex 24)
MYSQL_PASSWORD=$(openssl rand -hex 24)
GUACADMIN_PASSWORD=$(openssl rand -hex 12)
MYSQL_BIND=127.0.0.1
ENV
fi

if [ -n "${MYSQL_BIND:-}" ]; then
    sed -i "s/^MYSQL_BIND=.*/MYSQL_BIND=${MYSQL_BIND}/" .env
fi

# Placeholder certificate until a real one is supplied.
if [ ! -f certs/cert.crt ]; then
    openssl req -x509 -newkey rsa:2048 -nodes -days 365 -subj "/CN=$(hostname)" \
        -keyout certs/cert.key -out certs/cert.crt
fi

docker compose pull --quiet
# Uploads replace the mounted directories, so these two must be recreated.
docker compose up -d --force-recreate guacamole nginx

echo "Waiting for Guacamole..."
for _ in $(seq 60); do
    if curl -ksf -o /dev/null https://localhost/guacamole/; then
        echo "Guacamole is up."
        exit 0
    fi
    sleep 5
done

docker compose ps -a
docker compose logs --tail 50
echo "Guacamole did not respond within 5 minutes." >&2
exit 1
