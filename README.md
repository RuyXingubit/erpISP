# erpISP

ERP para provedores de internet.

## Stack

- **Backend:** Java 21, Spring Boot 3.4, Spring Modulith
- **Banco de Dados:** PostgreSQL 16 (schemas `erp` e `radius`)
- **Rede:** FreeRADIUS 3.2
- **Frontend:** Flutter
- **Web / TLS:** Caddy 2

## Instalação (Docker Compose)

```bash
git clone https://github.com/RuyXingubit/erpISP.git
cd erpISP

# Com domínio (HTTPS automático):
./scripts/generate-env.sh erp.seudominio.com.br

# Ou apenas IP (HTTP porta 80):
./scripts/generate-env.sh

docker compose up -d --build
```

No primeiro acesso, consulte o token único gerado no log para criar o administrador na interface web:

```bash
docker logs erpisp-backend | grep "SETUP TOKEN"
```

## Desenvolvimento

```bash
mvn -f backend/pom.xml test
flutter test frontend
```
