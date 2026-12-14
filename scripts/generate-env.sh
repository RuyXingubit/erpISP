#!/usr/bin/env bash
set -euo pipefail

DOMAIN_ARG="${1:-:80}"
FORCE_FLAG="${2:-}"
ENV_FILE=".env"

if [[ -f "${ENV_FILE}" && "${FORCE_FLAG}" != "--force" ]]; then
    echo "[erpISP] O arquivo ${ENV_FILE} já existe. Não foi sobrescrito (use '${0} ${DOMAIN_ARG} --force' se desejar recriar)."
    exit 0
fi

cat > "${ENV_FILE}" <<EOF
# ==============================================================================
# erpISP — Ambiente Gerado Automaticamente ($(date -u +"%Y-%m-%dT%H:%M:%SZ"))
# ==============================================================================

# Domínio para SSL automático no Caddy (ex: erp.seuprovedor.com.br).
# Use ":80" caso ainda esteja acessando apenas por IP sem domínio apontado.
ERP_DOMAIN=${DOMAIN_ARG}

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

# Portas no Host (Caddy gerencia 80 e 443 automaticamente)
WEB_HTTP_PORT=80
WEB_HTTPS_PORT=443
BACKEND_HTTP_PORT=8080
RADIUS_AUTH_PORT=1812
RADIUS_ACCT_PORT=1813
EOF

chmod 600 "${ENV_FILE}"
echo "[erpISP] Arquivo ${ENV_FILE} gerado com segredos fortes (ERP_DOMAIN=${DOMAIN_ARG})."
