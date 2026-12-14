# erpISP — ERP Simples, Modular e Seguro para Provedores de Internet

Monólito modular self-hosted para operação enxuta de provedores de internet (ISP), cobrindo o ciclo essencial de ponta a ponta:

1. **Setup Inicial Blindado (Zero Senha Padrão):** No primeiro boot, o sistema gera um **SETUP TOKEN** criptográfico de uso único nos logs do container e abre automaticamente a tela de criação do primeiro Administrador.
2. **Clientes & Endereços com Coordenadas (`latitude` / `longitude`)** com abertura rápida no OpenStreetMap.
3. **Catálogo de Planos & Contratos** com atributos RADIUS livres e presets (MikroTik, Huawei, Cisco, Pool de Bloqueio).
4. **Autenticação PPPoE e IPoE via FreeRADIUS 3** integrada ao PostgreSQL com isolamento estrito de privilégios (`erp_app` vs `radius_srv`) e reconhecimento dinâmico de concentradores (`NAS`) sem reiniciar container.
5. **Financeiro Enxuto & Plugável** com geração idempotente de lote mensal, baixa manual auditada, régua automática de inadimplência (movendo para o grupo `BLOQUEADO` + pacote UDP `Disconnect-Request` RFC 5176) e porta `PaymentGatewayPort` pronta para gateways Pix/Boleto.
6. **Segurança Operacional** com JWT HS256, RBAC (`ADMIN`, `FINANCEIRO`, `SUPORTE`), criptografia `AES-256-GCM` para segredos de rede em repouso, rate-limit contra força bruta e trilha de auditoria imutável (`audit_logs`).

---

## Arquitetura da Stack

- **Backend:** Java 21 + Spring Boot 3.4 + **Spring Modulith** (fronteiras de módulos verificadas em build + Outbox transacional no PostgreSQL, sem Kafka/RabbitMQ).
- **Banco de Dados:** PostgreSQL 16 (schemas isolados `erp` e `radius`).
- **Servidor RADIUS:** FreeRADIUS 3.2 (`rlm_sql_postgresql` + `dynamic-clients`).
- **Frontend:** Flutter (Web hoje via Nginx reverse proxy, compartilhando código para Desktop e Mobile).

---

## Deploy Rápido em VPS (Docker Compose)

1. Clone o repositório e gere o `.env` com chaves criptográficas aleatórias únicas:
   ```bash
   git clone https://github.com/RuyXingubit/erpISP.git
   cd erpISP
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
4. Acesse `http://<IP_DA_VPS>:8088` no navegador (ou coloque atrás de HTTPS/Caddy/Cloudflare), informe o **SETUP TOKEN** e cadastre o primeiro Administrador. Assim que concluído, a rota de setup é desativada permanentemente.

> **Recomendação de Firewall na VPS (UFW):**
> - Libere HTTPS/HTTP do painel apenas para os operadores (ou VPN) e restrinja as portas UDP `1812` e `1813` do FreeRADIUS **somente** ao IP público ou interface WireGuard dos seus concentradores (BNG/BRAS).

---

## Desenvolvimento Local e Testes

### Backend (Java 21 / Maven)
```bash
mvn -f backend/pom.xml test
```

### Frontend (Flutter)
```bash
flutter pub get --directory=frontend
flutter test frontend
flutter build web --release
```
