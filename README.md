# erpISP — ERP Simples, Modular e Seguro para Provedores de Internet

Monólito modular self-hosted para operação enxuta de provedores de internet (ISP), cobrindo o ciclo essencial de ponta a ponta:

1. **Setup Inicial Blindado (Zero Senha Padrão):** No primeiro boot, o sistema gera um **SETUP TOKEN** criptográfico de uso único nos logs do container e abre automaticamente a tela de criação do primeiro Administrador.
2. **SSL/HTTPS Automático com Caddy 2:** Basta informar o subdomínio do provedor (`ERP_DOMAIN=erp.seuprovedor.com.br`) para emissão e renovação automática de certificados Let's Encrypt / ZeroSSL com HTTP/2 e HTTP/3.
3. **Clientes & Endereços com Coordenadas (`latitude` / `longitude`)** com abertura rápida no OpenStreetMap.
4. **Catálogo de Planos & Contratos** com atributos RADIUS livres e presets (MikroTik, Huawei, Cisco, Pool de Bloqueio).
5. **Autenticação PPPoE e IPoE via FreeRADIUS 3** integrada ao PostgreSQL com isolamento estrito de privilégios (`erp_app` vs `radius_srv`) e reconhecimento dinâmico de concentradores (`NAS`) sem reiniciar container.
6. **Financeiro Enxuto & Plugável** com geração idempotente de lote mensal, baixa manual auditada, régua automática de inadimplência (movendo para o grupo `BLOQUEADO` + pacote UDP `Disconnect-Request` RFC 5176) e porta `PaymentGatewayPort` pronta para gateways Pix/Boleto.
7. **Segurança Operacional** com JWT HS256, RBAC (`ADMIN`, `FINANCEIRO`, `SUPORTE`), criptografia `AES-256-GCM` para segredos de rede em repouso, rate-limit contra força bruta e trilha de auditoria imutável (`audit_logs`).

---

## Arquitetura da Stack

- **Reverse Proxy & SSL:** Caddy 2 (`caddy:2-alpine`, HTTPS automático nas portas `80`/`443` + Flutter Web SPA).
- **Backend:** Java 21 + Spring Boot 3.4 + **Spring Modulith** (fronteiras de módulos verificadas em build + Outbox transacional no PostgreSQL, sem Kafka/RabbitMQ).
- **Banco de Dados:** PostgreSQL 16 (schemas isolados `erp` e `radius`).
- **Servidor RADIUS:** FreeRADIUS 3.2 (`rlm_sql_postgresql` + `dynamic-clients`).
- **Frontend:** Flutter (Web hoje via Caddy, compartilhando código para Desktop e Mobile).

---

## Deploy Rápido em VPS (Docker Compose + Caddy SSL)

1. Clone o repositório e gere o `.env` com chaves criptográficas aleatórias únicas:
   ```bash
   git clone https://github.com/RuyXingubit/erpISP.git
   cd erpISP

   # Com domínio apontado para o IP da VPS (ativa HTTPS/SSL automático Let's Encrypt):
   ./scripts/generate-env.sh erp.seudominio.com.br

   # Ou sem domínio ainda (acesso inicial por HTTP na porta 80):
   ./scripts/generate-env.sh
   ```
2. Construa e inicie os containers:
   ```bash
   docker compose up -d --build
   ```
3. Obtenha o **SETUP TOKEN** de uso único gerado no primeiro boot:
   ```bash
   docker logs erpisp-backend | grep "SETUP TOKEN"
   ```
4. Acesse `https://erp.seudominio.com.br` (ou `http://<IP_DA_VPS>`), informe o **SETUP TOKEN** e cadastre o primeiro Administrador. Assim que concluído, a rota de setup é desativada permanentemente.

> **Recomendação de Firewall na VPS (UFW):**
> - Libere `80/tcp` e `443/tcp` (e `443/udp` para HTTP/3) para o Caddy SSL, e restrinja as portas UDP `1812` e `1813` do FreeRADIUS **somente** ao IP público ou interface WireGuard dos seus concentradores (BNG/BRAS).
