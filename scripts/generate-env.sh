#!/usr/bin/env bash
set -euo pipefail

ENV_FILE="${1:-.env}"

if [[ -f "${ENV_FILE}" && "${2:-}" != "--force" ]]; then
    echo "[erpISP] O arquivo ${ENV_FILE} já existe. Não foi sobrescrito (use '${0} .env --force' se desejar recriar)."
    exit 0
fi

cat > "${ENV_FILE}" <<EOF
# ==============================================================================
# erpISP — Ambiente Gerado Automaticamente ($(date -u +"%Y-%m-%dT%H:%M:%SZ"))
# ==============================================================================

POSTGRES_DB=erp_isp
POSTGRES_SUPERUSER=postgres
POSTGRES_SUPERUSER_PASSWORD=$(openssl rand -hex 24)

ERP_DB_USER=erp_app
ERP_DB_PASSWORD=$(openssl rand -hex 24)

RADIUS_DB_USER=radius_srv
RADIUS_DB_PASSWORD=$(openssl rand -hex 24)

# Chaves criptográficas (AES-256-GCM 32 bytes Base64 e Segredo HMAC-SHA256 JWT)
ERP_MASTER_KEY=$(openssl rand -base64 32)
ERP_JWT_SECRET=$(openssl rand -base64 48 | tr -d '\n')

# Segredo local apenas para diagnóstico interno radtest em 127.0.0.1
RADIUS_FALLBACK_SECRET=$(openssl rand -hex 20)

# Portas no Host
WEB_HTTP_PORT=8088
BACKEND_HTTP_PORT=8080
RADIUS_AUTH_PORT=1812
RADIUS_ACCT_PORT=1813
EOF

chmod 600 "${ENV_FILE}"
echo "[erpISP] Arquivo ${ENV_FILE} gerado com segredos aleatórios fortes (permissão 600)."
