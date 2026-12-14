#!/usr/bin/env bash
set -euo pipefail

DB_HOST="${RADIUS_DB_HOST:-postgres}"
DB_PORT="${RADIUS_DB_PORT:-5432}"
DB_NAME="${POSTGRES_DB:-erp_isp}"
DB_USER="${RADIUS_DB_USER:-radius_srv}"
DB_PASS="${RADIUS_DB_PASSWORD:-change_me_radius_srv_pwd}"
LOCAL_SECRET="${RADIUS_FALLBACK_SECRET:-testing123_change_in_prod}"

echo "[erpISP-FreeRADIUS] Aguardando PostgreSQL e tabelas do schema radius (${DB_HOST}:${DB_PORT}/${DB_NAME})..."
until PGPASSWORD="${DB_PASS}" psql -h "${DB_HOST}" -p "${DB_PORT}" -U "${DB_USER}" -d "${DB_NAME}" -c "SELECT 1 FROM nas LIMIT 1;" >/dev/null 2>&1; do
    sleep 2
done
echo "[erpISP-FreeRADIUS] Conexão SQL validada com sucesso."

FR_DIR="/etc/freeradius/3.0"

cat > "${FR_DIR}/mods-available/sql" <<EOF
sql {
    driver = "rlm_sql_postgresql"
    dialect = "postgresql"

    server = "${DB_HOST}"
    port = ${DB_PORT}
    login = "${DB_USER}"
    password = "${DB_PASS}"
    radius_db = "${DB_NAME}"

    acct_table1 = "radacct"
    acct_table2 = "radacct"
    postauth_table = "radpostauth"
    authcheck_table = "radcheck"
    groupcheck_table = "radgroupcheck"
    authreply_table = "radreply"
    groupreply_table = "radgroupreply"
    usergroup_table = "radusergroup"
    client_table = "nas"

    delete_stale_sessions = yes
    read_groups = yes
    read_profiles = yes
    read_clients = yes

    pool {
        start = 2
        min = 1
        max = 16
        spare = 2
        uses = 0
        retry_delay = 10
        lifetime = 0
        idle_timeout = 60
    }

    group_attribute = "SQL-Group"
    \$INCLUDE \${modconfdir}/\${.:name}/main/\${dialect}/queries.conf
}
EOF

ln -sf "${FR_DIR}/mods-available/sql" "${FR_DIR}/mods-enabled/sql"

# Suporte a Dynamic Clients via SQL para reconhecer novos concentradores (NAS) cadastrados no ERP sem reiniciar o container
cat > "${FR_DIR}/sites-available/erp-dynamic-clients" <<'EOF'
client dynamic_erp_nas {
    ipaddr = 0.0.0.0/0
    dynamic_clients = erp_dynamic_client_server
    lifetime = 300
}

server erp_dynamic_client_server {
    authorize {
        if ("%{sql:SELECT nasname FROM nas WHERE nasname = '%{Packet-Src-IP-Address}'}") {
            update control {
                &FreeRADIUS-Client-IP-Address = "%{Packet-Src-IP-Address}"
                &FreeRADIUS-Client-Shortname = "%{sql:SELECT shortname FROM nas WHERE nasname = '%{Packet-Src-IP-Address}'}"
                &FreeRADIUS-Client-Secret = "%{sql:SELECT secret FROM nas WHERE nasname = '%{Packet-Src-IP-Address}'}"
                &FreeRADIUS-Client-NAS-Type = "%{sql:SELECT COALESCE(type, 'other') FROM nas WHERE nasname = '%{Packet-Src-IP-Address}'}"
            }
            ok
        }
    }
}
EOF

ln -sf "${FR_DIR}/sites-available/erp-dynamic-clients" "${FR_DIR}/sites-enabled/erp-dynamic-clients"

# Cliente localhost apenas para healthcheck/diagnóstico interno
cat > "${FR_DIR}/clients.conf" <<EOF
client localhost {
    ipaddr = 127.0.0.1
    proto = *
    secret = ${LOCAL_SECRET}
    require_message_authenticator = no
    nas_type = other
}
EOF

chown -R freerad:freerad "${FR_DIR}/mods-available/sql" "${FR_DIR}/clients.conf" "${FR_DIR}/sites-available/erp-dynamic-clients"

echo "[erpISP-FreeRADIUS] Iniciando servidor FreeRADIUS..."
exec freeradius -f
