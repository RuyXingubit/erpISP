#!/usr/bin/env bash
set -euo pipefail

ENV_FILE="${ENV_FILE:-.env}"
CONTAINER_NAME="${POSTGRES_CONTAINER:-erpisp-postgres}"
BACKEND_CONTAINER="${BACKEND_CONTAINER:-erpisp-backend}"

usage() {
    echo "Uso: $0 [--yes] <caminho/arquivo.dump>"
}

read_env_var() {
    local key="$1"
    local file="$2"
    local line val
    [[ -f "$file" ]] || return 0
    line=$(grep -E "^[[:space:]]*${key}=" "$file" | tail -n 1 || true)
    [[ -n "$line" ]] || return 0
    val="${line#*=}"
    val="${val%$'\r'}"
    val="${val#"${val%%[![:space:]]*}"}"
    val="${val%"${val##*[![:space:]]}"}"
    if [[ ${#val} -ge 2 ]]; then
        if [[ ( "$val" == \"*\" ) || ( "$val" == \'*\' ) ]]; then
            val="${val:1:${#val}-2}"
        fi
    fi
    printf '%s' "$val"
}

AUTO_YES=false
DUMP_FILE=""

while [[ $# -gt 0 ]]; do
    case "$1" in
        --yes)
            AUTO_YES=true
            shift
            ;;
        -h|--help)
            usage
            exit 0
            ;;
        -*)
            echo "[erpISP] Opção inválida: $1" >&2
            usage >&2
            exit 1
            ;;
        *)
            if [[ -n "$DUMP_FILE" ]]; then
                echo "[erpISP] Argumento inesperado: $1" >&2
                usage >&2
                exit 1
            fi
            DUMP_FILE="$1"
            shift
            ;;
    esac
done

if [[ -z "$DUMP_FILE" ]]; then
    usage >&2
    exit 1
fi

if [[ ! -f "$DUMP_FILE" || ! -r "$DUMP_FILE" ]]; then
    echo "[erpISP] Erro: arquivo de dump não encontrado ou ilegível: $DUMP_FILE" >&2
    exit 1
fi

if [[ -z "${POSTGRES_DB:-}" ]]; then
    POSTGRES_DB="$(read_env_var POSTGRES_DB "$ENV_FILE")"
fi
POSTGRES_DB="${POSTGRES_DB:-erp_isp}"

if [[ -z "${POSTGRES_SUPERUSER:-}" ]]; then
    POSTGRES_SUPERUSER="$(read_env_var POSTGRES_SUPERUSER "$ENV_FILE")"
fi
POSTGRES_SUPERUSER="${POSTGRES_SUPERUSER:-postgres}"

if [[ -z "${ERP_DB_USER:-}" ]]; then
    ERP_DB_USER="$(read_env_var ERP_DB_USER "$ENV_FILE")"
fi
ERP_DB_USER="${ERP_DB_USER:-erp_app}"

if ! docker inspect -f '{{.State.Running}}' "$CONTAINER_NAME" 2>/dev/null | grep -qx 'true'; then
    echo "[erpISP] Erro: container '$CONTAINER_NAME' não está em execução." >&2
    exit 1
fi

echo "[erpISP] Validando integridade do backup '$DUMP_FILE'..."
if ! docker exec -i "$CONTAINER_NAME" pg_restore --list < "$DUMP_FILE" >/dev/null; then
    echo "[erpISP] Erro: arquivo de backup inválido ou corrompido: $DUMP_FILE" >&2
    exit 1
fi

if [[ "$AUTO_YES" != "true" ]]; then
    echo "[erpISP] ATENÇÃO: todos os dados atuais de '${POSTGRES_DB}' serão substituídos pelo conteúdo de '${DUMP_FILE}'."
    read -r -p "Digite CONFIRMAR para prosseguir: " confirm_input
    if [[ "$confirm_input" != "CONFIRMAR" ]]; then
        echo "[erpISP] Restauração cancelada."
        exit 1
    fi
fi

echo "[erpISP] Parando serviços backend e freeradius..."
docker compose stop backend freeradius

echo "[erpISP] Encerrando sessões ativas em '${POSTGRES_DB}'..."
docker exec -i "$CONTAINER_NAME" psql -v ON_ERROR_STOP=1 -U "$POSTGRES_SUPERUSER" -d postgres -v target_db="$POSTGRES_DB" <<'EOSQL' >/dev/null
SELECT pg_terminate_backend(pid)
FROM pg_stat_activity
WHERE datname = :'target_db'
  AND pid <> pg_backend_pid();
EOSQL

echo "[erpISP] Restaurando dump em '${POSTGRES_DB}'..."
docker exec -i "$CONTAINER_NAME" pg_restore -U "${POSTGRES_SUPERUSER:-postgres}" -d "${POSTGRES_DB:-erp_isp}" --clean --if-exists --no-owner < "$DUMP_FILE"

echo "[erpISP] Reaplicando propriedade dos schemas erp/radius para '${ERP_DB_USER}'..."
docker exec -i "$CONTAINER_NAME" psql -v ON_ERROR_STOP=1 -U "$POSTGRES_SUPERUSER" -d "$POSTGRES_DB" -v erp_user="$ERP_DB_USER" <<'EOSQL' >/dev/null
SELECT set_config('erp.restore_owner', :'erp_user', false);
DO $$
DECLARE
    v_erp_user TEXT := current_setting('erp.restore_owner');
    r RECORD;
BEGIN
    IF EXISTS (SELECT 1 FROM pg_catalog.pg_roles WHERE rolname = v_erp_user) THEN
        IF EXISTS (SELECT 1 FROM information_schema.schemata WHERE schema_name = 'erp') THEN
            EXECUTE format('ALTER SCHEMA erp OWNER TO %I', v_erp_user);
        END IF;
        IF EXISTS (SELECT 1 FROM information_schema.schemata WHERE schema_name = 'radius') THEN
            EXECUTE format('ALTER SCHEMA radius OWNER TO %I', v_erp_user);
        END IF;
        FOR r IN
            SELECT schemaname, tablename
            FROM pg_catalog.pg_tables
            WHERE schemaname IN ('erp', 'radius')
        LOOP
            EXECUTE format('ALTER TABLE %I.%I OWNER TO %I', r.schemaname, r.tablename, v_erp_user);
        END LOOP;
        FOR r IN
            SELECT n.nspname AS schema_name, c.relname AS seq_name
            FROM pg_catalog.pg_class c
            JOIN pg_catalog.pg_namespace n ON n.oid = c.relnamespace
            LEFT JOIN pg_catalog.pg_depend d ON d.objid = c.oid AND d.deptype = 'a' AND d.classid = 'pg_catalog.pg_class'::regclass
            WHERE c.relkind = 'S'
              AND n.nspname IN ('erp', 'radius')
              AND d.objid IS NULL
        LOOP
            EXECUTE format('ALTER SEQUENCE %I.%I OWNER TO %I', r.schema_name, r.seq_name, v_erp_user);
        END LOOP;
        FOR r IN
            SELECT schemaname, viewname
            FROM pg_catalog.pg_views
            WHERE schemaname IN ('erp', 'radius')
        LOOP
            EXECUTE format('ALTER VIEW %I.%I OWNER TO %I', r.schemaname, r.viewname, v_erp_user);
        END LOOP;
    END IF;
END
$$;
EOSQL

echo "[erpISP] Reiniciando backend e freeradius..."
docker compose start backend freeradius

echo "[erpISP] Aguardando healthcheck de '${BACKEND_CONTAINER}' (até 60s)..."
for ((i = 0; i < 30; i++)); do
    HEALTH_STATUS="$(docker inspect -f '{{if .State.Health}}{{.State.Health.Status}}{{else}}{{.State.Status}}{{end}}' "$BACKEND_CONTAINER" 2>/dev/null || echo "unknown")"
    if [[ "$HEALTH_STATUS" == "healthy" ]]; then
        echo "[erpISP] Restauração concluída e backend saudável."
        exit 0
    fi
    sleep 2
done

echo "[erpISP] Erro: '${BACKEND_CONTAINER}' não ficou healthy em 60s (status atual: ${HEALTH_STATUS:-unknown}). Consulte 'docker logs ${BACKEND_CONTAINER} --tail 50'." >&2
exit 1
