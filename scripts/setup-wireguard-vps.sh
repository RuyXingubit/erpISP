#!/usr/bin/env bash
set -euo pipefail

WG_IFACE="${WG_IFACE:-wg0}"
WG_PORT="${WG_PORT:-51820}"
VPS_WG_IP="${VPS_WG_IP:-10.99.0.1/24}"
BNG_WG_IP="${BNG_WG_IP:-10.99.0.2/32}"
WG_DIR="/etc/wireguard"
WG_CONF="${WG_DIR}/${WG_IFACE}.conf"

FORCE=false
VPS_ENDPOINT="${VPS_PUBLIC_ENDPOINT:-}"

usage() {
    cat <<EOF
Uso: sudo $0 [--force] [ip_ou_dominio_publico_vps]

Configura o túnel WireGuard (${WG_IFACE}) na VPS do erpISP para tráfego RADIUS
(1812/1813/udp) e CoA Disconnect (3799/udp) com o concentrador BNG/NAS.

Variáveis opcionais:
  WG_PORT=51820          Porta UDP do WireGuard na VPS
  VPS_WG_IP=10.99.0.1/24 IP/máscara da interface ${WG_IFACE} na VPS
  BNG_WG_IP=10.99.0.2/32 IP/máscara permitida do peer BNG
  VPS_PUBLIC_ENDPOINT    IP ou domínio público da VPS (para o comando MikroTik)
EOF
}

while [[ $# -gt 0 ]]; do
    case "$1" in
        --force)
            FORCE=true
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
            if [[ -n "$VPS_ENDPOINT" ]]; then
                echo "[erpISP] Argumento inesperado: $1" >&2
                usage >&2
                exit 1
            fi
            VPS_ENDPOINT="$1"
            shift
            ;;
    esac
done

if [[ "${EUID:-$(id -u)}" -ne 0 ]]; then
    echo "[erpISP] Erro: execute como root (ex: sudo $0)." >&2
    exit 1
fi

if [[ -f "$WG_CONF" && "$FORCE" != "true" ]]; then
    echo "[erpISP] O arquivo ${WG_CONF} já existe. Use --force para sobrescrever e gerar novas chaves." >&2
    exit 1
fi

if ! command -v wg >/dev/null 2>&1 || ! command -v wg-quick >/dev/null 2>&1; then
    echo "[erpISP] Instalando wireguard-tools..."
    if command -v apt-get >/dev/null 2>&1; then
        export DEBIAN_FRONTEND=noninteractive
        apt-get update -qq
        apt-get install -y -qq wireguard-tools
    elif command -v dnf >/dev/null 2>&1; then
        dnf install -y wireguard-tools
    else
        echo "[erpISP] Erro: instale 'wireguard-tools' manualmente e execute novamente." >&2
        exit 1
    fi
fi

if [[ -z "$VPS_ENDPOINT" ]]; then
    if command -v curl >/dev/null 2>&1; then
        DETECTED_IP="$(curl -4 -fsS --max-time 3 https://api.ipify.org 2>/dev/null || true)"
        if [[ "$DETECTED_IP" =~ ^[0-9]+\.[0-9]+\.[0-9]+\.[0-9]+$ ]]; then
            VPS_ENDPOINT="$DETECTED_IP"
        fi
    fi
fi
VPS_ENDPOINT="${VPS_ENDPOINT:-<IP_PUBLICO_DA_VPS>}"

VPS_WG_ADDR="${VPS_WG_IP%%/*}"
VPS_WG_CIDR="${VPS_WG_IP#*/}"
BNG_WG_ADDR="${BNG_WG_IP%%/*}"

umask 077
mkdir -p "$WG_DIR"
chmod 700 "$WG_DIR"

SERVER_PRIV_KEY="$(wg genkey)"
SERVER_PUB_KEY="$(printf '%s' "$SERVER_PRIV_KEY" | wg pubkey)"
BNG_PRIV_KEY="$(wg genkey)"
BNG_PUB_KEY="$(printf '%s' "$BNG_PRIV_KEY" | wg pubkey)"

cat > "$WG_CONF" <<EOF
[Interface]
Address = ${VPS_WG_IP}
ListenPort = ${WG_PORT}
PrivateKey = ${SERVER_PRIV_KEY}

[Peer]
# BNG / Concentrador MikroTik
PublicKey = ${BNG_PUB_KEY}
AllowedIPs = ${BNG_WG_IP}
EOF

chmod 600 "$WG_CONF"

if command -v systemctl >/dev/null 2>&1; then
    systemctl enable "wg-quick@${WG_IFACE}" >/dev/null
    if systemctl is-active --quiet "wg-quick@${WG_IFACE}"; then
        systemctl restart "wg-quick@${WG_IFACE}"
    else
        systemctl start "wg-quick@${WG_IFACE}"
    fi
else
    wg-quick down "$WG_IFACE" 2>/dev/null || true
    wg-quick up "$WG_IFACE"
fi

cat <<EOF

[erpISP] Túnel WireGuard (${WG_IFACE}) configurado e ativo!
  - IP da VPS no túnel : ${VPS_WG_IP}
  - IP do BNG no túnel : ${BNG_WG_IP}
  - Porta UDP WireGuard: ${WG_PORT}

1) Libere apenas a porta ${WG_PORT}/udp no firewall da VPS (nunca exponha 1812/1813/udp na interface pública):
   ufw allow ${WG_PORT}/udp
   # Em hosts com Docker, bloqueie 1812/1813 na interface pública (ex: eth0) via DOCKER-USER:
   # iptables -I DOCKER-USER -i <interface_publica> -p udp --dport 1812:1813 -j DROP

2) Cole os comandos abaixo no terminal do MikroTik RouterOS v7
   (substitua <SEGREDO_RADIUS> e, se necessário, ${VPS_ENDPOINT}):

/interface wireguard
add listen-port=${WG_PORT} mtu=1420 name=wg-erpisp private-key="${BNG_PRIV_KEY}"

/interface wireguard peers
add allowed-address=${VPS_WG_ADDR}/32 endpoint-address=${VPS_ENDPOINT} endpoint-port=${WG_PORT} interface=wg-erpisp comment="erpISP VPS" persistent-keepalive=25s public-key="${SERVER_PUB_KEY}"

/ip address
add address=${BNG_WG_ADDR}/${VPS_WG_CIDR} interface=wg-erpisp

/radius
add address=${VPS_WG_ADDR} authentication-port=1812 accounting-port=1813 secret="<SEGREDO_RADIUS>" service=ppp,dhcp timeout=3s src-address=${BNG_WG_ADDR}

/radius incoming
set accept=yes port=3799

3) No painel web do erpISP, acesse Rede -> Concentradores -> Novo Concentrador:
   - IP do Concentrador (NAS): ${BNG_WG_ADDR}
   - Porta CoA: 3799
   - Segredo RADIUS: mesmo <SEGREDO_RADIUS> definido acima
   - Tipo: mikrotik (ou other)
EOF
