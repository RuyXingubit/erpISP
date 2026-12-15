# erpISP

ERP para provedores de internet (ISP) com provisionamento RADIUS e cobrança integrada.

## Stack

- **Backend:** Java 21, Spring Boot 3.4, Spring Modulith
- **Banco de Dados:** PostgreSQL 16 (schemas `erp` e `radius`)
- **Rede:** FreeRADIUS 3.2 (PPPoE/IPoE e CoA Disconnect RFC 5176)
- **Frontend:** Flutter Web
- **Web / TLS:** Caddy 2

## Instalação

```bash
git clone https://github.com/RuyXingubit/erpISP.git
cd erpISP

# Com domínio (HTTPS automático via Caddy):
./scripts/generate-env.sh erp.seudominio.com.br

# Ou apenas IP (HTTP porta 80):
./scripts/generate-env.sh

docker compose up -d --build
```

## Primeiro Acesso

Na primeira inicialização (sem administradores cadastrados), obtenha o token único nos logs do backend para concluir o setup inicial na interface web:

```bash
docker logs erpisp-backend | grep "SETUP TOKEN"
```

## Cobrança PIX (Xingubit Pay)

Gateway oficial integrado: **Xingubit Pay** (`https://pay.xingubit.com.br`, autenticação OAuth 2.0).

1. No painel web, acesse **Configurações -> Cobrança**.
2. Habilite o **Xingubit Pay** (e, se desejar, a emissão automática nas faturas), informe **`Client ID`** e **`Client Secret`**, escolha a modalidade (`COBV` — Pix com Vencimento, com validade, multa e juros configuráveis; ou `COB` — Pix Imediato) e valide via **Testar Conexão**.
3. No painel do Xingubit Pay, cadastre o webhook apontando para:

```text
POST https://<dominio>/api/billing/webhooks/xingubit
```

A baixa é idempotente e confirma o status do `txId` via consulta autoritativa (`GET /v1/charges/{txId}`) na API da Xingubit Pay antes de liquidar a fatura.

## Túnel WireGuard para Concentrador / CoA

Evite expor `1812/1813/udp` (RADIUS) e `3799/udp` (CoA Disconnect) na internet pública. Execute na VPS:

```bash
sudo ./scripts/setup-wireguard-vps.sh
```

O script instala `wireguard-tools` (se necessário), gera pares de chaves dinâmicos, cria `/etc/wireguard/wg0.conf` (`10.99.0.1/24` na VPS, `10.99.0.2/32` no BNG, porta UDP `51820`) e imprime os comandos **MikroTik RouterOS v7** prontos para colar.

Em seguida, cadastre o concentrador em **Rede -> Concentradores** com IP `10.99.0.2`, porta CoA `3799` e o mesmo segredo RADIUS configurado no MikroTik.

## Backup e Restauração

### Gerar backup

```bash
./scripts/backup-erp.sh
```

- Salva dump customizado (`pg_dump -Fc`, schemas `erp` e `radius`) em `${BACKUP_DIR:-./backups}` (`chmod 700`) e valida com `pg_restore --list`.
- Remove dumps `erpisp_db_*.dump` com mais de `${RETENTION_DAYS:-14}` dias.
- Se `BACKUP_PASSPHRASE` estiver definida no ambiente, também gera backup criptografado do `.env` (`AES-256-CBC` com PBKDF2):

```bash
BACKUP_PASSPHRASE="<sua-frase-secreta>" ./scripts/backup-erp.sh
```

### Restaurar backup

```bash
./scripts/restore-erp.sh ./backups/erpisp_db_YYYYMMDD_HHMMSS.dump
# Ou sem prompt interativo:
./scripts/restore-erp.sh --yes ./backups/erpisp_db_YYYYMMDD_HHMMSS.dump
```

O script valida o dump, solicita `CONFIRMAR` (ou `--yes`), para `backend` e `freeradius`, encerra sessões ativas no banco, executa `pg_restore --clean --if-exists --no-owner`, reaplica permissões dos schemas, reinicia os serviços e aguarda o healthcheck do `erpisp-backend`.

## Testes Locais

```bash
bash -n scripts/*.sh
mvn -f backend/pom.xml test
(cd frontend && flutter analyze --no-fatal-infos && flutter test)
```
