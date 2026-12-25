#!/bin/bash
# Generates the MySQL init script and replaces the default guacadmin password,
# so the server never starts with guacadmin/guacadmin.
set -euo pipefail

/opt/guacamole/bin/initdb.sh --mysql > /init/001-schema.sql

# Guacamole stores SHA-256(password + uppercase hex of salt).
cat > /init/002-admin-password.sql <<SQL
SET @salt = RANDOM_BYTES(32);
UPDATE guacamole_user
SET password_salt = @salt,
    password_hash = UNHEX(SHA2(CONCAT('${GUACADMIN_PASSWORD}', HEX(@salt)), 256)),
    password_date = NOW()
WHERE entity_id = (
    SELECT entity_id FROM guacamole_entity
    WHERE name = 'guacadmin' AND type = 'USER'
);
SQL
