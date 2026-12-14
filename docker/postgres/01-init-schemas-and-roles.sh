#!/usr/bin/env bash
set -euo pipefail

psql -v ON_ERROR_STOP=1 --username "$POSTGRES_USER" --dbname "$POSTGRES_DB" <<-EOSQL
    -- Criar roles isoladas para o ERP e para o FreeRADIUS
    DO \$\$
    BEGIN
        IF NOT EXISTS (SELECT FROM pg_catalog.pg_roles WHERE rolname = '${ERP_DB_USER}') THEN
            CREATE ROLE ${ERP_DB_USER} WITH LOGIN PASSWORD '${ERP_DB_PASSWORD}';
        END IF;
        IF NOT EXISTS (SELECT FROM pg_catalog.pg_roles WHERE rolname = '${RADIUS_DB_USER}') THEN
            CREATE ROLE ${RADIUS_DB_USER} WITH LOGIN PASSWORD '${RADIUS_DB_PASSWORD}';
        END IF;
    END
    \$\$;

    -- Criar schemas separados
    CREATE SCHEMA IF NOT EXISTS erp AUTHORIZATION ${ERP_DB_USER};
    CREATE SCHEMA IF NOT EXISTS radius AUTHORIZATION ${ERP_DB_USER};

    -- Revogar criação arbitrária no schema public
    REVOKE CREATE ON SCHEMA public FROM PUBLIC;

    -- Configurar search_path padrão de cada aplicação
    ALTER ROLE ${ERP_DB_USER} SET search_path TO erp, public;
    ALTER ROLE ${RADIUS_DB_USER} SET search_path TO radius;

    -- Garantir que radius_srv só enxerga o schema radius (zero acesso ao schema erp)
    REVOKE ALL ON SCHEMA erp FROM ${RADIUS_DB_USER};
    GRANT USAGE ON SCHEMA radius TO ${RADIUS_DB_USER};
    GRANT CONNECT, CREATE ON DATABASE ${POSTGRES_DB} TO ${ERP_DB_USER};
    GRANT CONNECT ON DATABASE ${POSTGRES_DB} TO ${RADIUS_DB_USER};
EOSQL
