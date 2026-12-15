#!/usr/bin/env bash
set -euo pipefail

ENV_FILE="${ENV_FILE:-.env}"
BACKUP_DIR="${BACKUP_DIR:-./backups}"
RETENTION_DAYS="${RETENTION_DAYS:-14}"
CONTAINER_NAME="${POSTGRES_CONTAINER:-erpisp-postgres}"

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

if [[ -z "${POSTGRES_DB:-}" ]]; then
    POSTGRES_DB="$(read_env_var POSTGRES_DB "$ENV_FILE")"
fi
POSTGRES_DB="${POSTGRES_DB:-erp_isp}"

if [[ -z "${POSTGRES_SUPERUSER:-}" ]]; then
    POSTGRES_SUPERUSER="$(read_env_var POSTGRES_SUPERUSER "$ENV_FILE")"
fi
POSTGRES_SUPERUSER="${POSTGRES_SUPERUSER:-postgres}"

if ! [[ "$RETENTION_DAYS" =~ ^[0-9]+$ ]]; then
    echo "[erpISP] Erro: RETENTION_DAYS deve ser um inteiro não negativo (atual: '$RETENTION_DAYS')." >&2
    exit 1
fi

if ! docker inspect -f '{{.State.Running}}' "$CONTAINER_NAME" 2>/dev/null | grep -qx 'true'; then
    echo "[erpISP] Erro: container '$CONTAINER_NAME' não está em execução." >&2
    exit 1
fi

mkdir -p "$BACKUP_DIR"
chmod 700 "$BACKUP_DIR"

TIMESTAMP="$(date -u +"%Y%m%d_%H%M%S")"
DUMP_FILE="${BACKUP_DIR}/erpisp_db_${TIMESTAMP}.dump"
ENV_ENC_FILE="${BACKUP_DIR}/erpisp_env_${TIMESTAMP}.enc"

cleanup_failed_dump() {
    rm -f "$DUMP_FILE"
}
trap cleanup_failed_dump ERR

echo "[erpISP] Gerando dump PostgreSQL (${POSTGRES_DB})..."
docker exec "$CONTAINER_NAME" pg_dump -U "${POSTGRES_SUPERUSER:-postgres}" -Fc "${POSTGRES_DB:-erp_isp}" > "$DUMP_FILE"
chmod 600 "$DUMP_FILE"

echo "[erpISP] Validando integridade do dump..."
docker exec -i "$CONTAINER_NAME" pg_restore --list < "$DUMP_FILE" >/dev/null
trap - ERR

echo "[erpISP] Backup do banco concluído: $DUMP_FILE"

if [[ -n "${BACKUP_PASSPHRASE:-}" ]]; then
    if [[ -f "$ENV_FILE" ]]; then
        export BACKUP_PASSPHRASE
        if ! openssl enc -aes-256-cbc -pbkdf2 -salt -pass env:BACKUP_PASSPHRASE -in "$ENV_FILE" -out "$ENV_ENC_FILE"; then
            rm -f "$ENV_ENC_FILE"
            echo "[erpISP] Erro ao criptografar $ENV_FILE." >&2
            exit 1
        fi
        chmod 600 "$ENV_ENC_FILE"
        echo "[erpISP] Backup criptografado de $ENV_FILE concluído: $ENV_ENC_FILE"
    else
        echo "[erpISP] Aviso: BACKUP_PASSPHRASE definido, mas '$ENV_FILE' não foi encontrado." >&2
    fi
fi

find "$BACKUP_DIR" -maxdepth 1 -type f -name 'erpisp_db_*.dump' -mtime +"$RETENTION_DAYS" -delete
find "$BACKUP_DIR" -maxdepth 1 -type f -name 'erpisp_env_*.enc' -mtime +"$RETENTION_DAYS" -delete
echo "[erpISP] Limpeza concluída (backups com mais de ${RETENTION_DAYS} dias removidos)."
