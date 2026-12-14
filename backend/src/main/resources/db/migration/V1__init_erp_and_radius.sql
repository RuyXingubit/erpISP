-- =============================================================================
-- V1: Fundação erpISP — Schemas isolados `erp` e `radius`
-- =============================================================================

CREATE SCHEMA IF NOT EXISTS erp;
CREATE SCHEMA IF NOT EXISTS radius;

-- -----------------------------------------------------------------------------
-- 1. Outbox Transacional do Spring Modulith (erp.event_publication)
-- -----------------------------------------------------------------------------
CREATE TABLE erp.event_publication (
    id               UUID PRIMARY KEY,
    listener_id      TEXT NOT NULL,
    event_type       TEXT NOT NULL,
    serialized_event TEXT NOT NULL,
    publication_date TIMESTAMPTZ NOT NULL,
    completion_date  TIMESTAMPTZ
);
CREATE INDEX idx_event_publication_incomplete
    ON erp.event_publication (publication_date)
    WHERE completion_date IS NULL;

-- -----------------------------------------------------------------------------
-- 2. Identidade & Auditoria (Módulos identity e shared)
-- -----------------------------------------------------------------------------
CREATE TABLE erp.users (
    id            UUID PRIMARY KEY,
    email         VARCHAR(180) NOT NULL UNIQUE,
    password_hash VARCHAR(255) NOT NULL,
    full_name     VARCHAR(160) NOT NULL,
    role          VARCHAR(32)  NOT NULL CHECK (role IN ('ADMIN', 'FINANCEIRO', 'SUPORTE')),
    active        BOOLEAN      NOT NULL DEFAULT TRUE,
    created_at    TIMESTAMPTZ  NOT NULL DEFAULT NOW()
);

CREATE TABLE erp.audit_logs (
    id            BIGSERIAL PRIMARY KEY,
    actor_user_id UUID REFERENCES erp.users(id),
    actor_email   VARCHAR(180),
    action        VARCHAR(80)  NOT NULL,
    entity_type   VARCHAR(80)  NOT NULL,
    entity_id     VARCHAR(80)  NOT NULL,
    details_json  TEXT,
    ip_address    VARCHAR(64),
    created_at    TIMESTAMPTZ  NOT NULL DEFAULT NOW()
);
CREATE INDEX idx_audit_logs_created_at ON erp.audit_logs (created_at DESC);
CREATE INDEX idx_audit_logs_entity ON erp.audit_logs (entity_type, entity_id);

-- -----------------------------------------------------------------------------
-- 3. Clientes & Endereços com Coordenadas (Módulo customers)
-- -----------------------------------------------------------------------------
CREATE TABLE erp.customers (
    id          UUID PRIMARY KEY,
    person_type VARCHAR(4)   NOT NULL CHECK (person_type IN ('PF', 'PJ')),
    document    VARCHAR(20)  NOT NULL UNIQUE,
    name        VARCHAR(180) NOT NULL,
    phone       VARCHAR(32),
    email       VARCHAR(180),
    active      BOOLEAN      NOT NULL DEFAULT TRUE,
    created_at  TIMESTAMPTZ  NOT NULL DEFAULT NOW()
);
CREATE INDEX idx_customers_name ON erp.customers (LOWER(name));

CREATE TABLE erp.customer_addresses (
    id           UUID PRIMARY KEY,
    customer_id  UUID           NOT NULL REFERENCES erp.customers(id) ON DELETE CASCADE,
    label        VARCHAR(60)    NOT NULL DEFAULT 'Instalação',
    street       VARCHAR(180)   NOT NULL,
    number       VARCHAR(30)    NOT NULL,
    neighborhood VARCHAR(120)   NOT NULL,
    city         VARCHAR(120)   NOT NULL,
    state        VARCHAR(2)     NOT NULL,
    zip_code     VARCHAR(16),
    reference    VARCHAR(255),
    latitude     NUMERIC(10, 7),
    longitude    NUMERIC(10, 7),
    created_at   TIMESTAMPTZ    NOT NULL DEFAULT NOW(),
    CONSTRAINT chk_latitude_range CHECK (latitude IS NULL OR (latitude >= -90 AND latitude <= 90)),
    CONSTRAINT chk_longitude_range CHECK (longitude IS NULL OR (longitude >= -180 AND longitude <= 180))
);
CREATE INDEX idx_customer_addresses_customer ON erp.customer_addresses (customer_id);

-- -----------------------------------------------------------------------------
-- 4. Planos, Atributos RADIUS e Contratos (Módulo contracts)
-- -----------------------------------------------------------------------------
CREATE TABLE erp.plans (
    id               UUID PRIMARY KEY,
    code             VARCHAR(64)    NOT NULL UNIQUE,
    name             VARCHAR(120)   NOT NULL,
    download_kbps    INTEGER        NOT NULL CHECK (download_kbps > 0),
    upload_kbps      INTEGER        NOT NULL CHECK (upload_kbps > 0),
    monthly_price    NUMERIC(10, 2) NOT NULL CHECK (monthly_price >= 0),
    is_block_profile BOOLEAN        NOT NULL DEFAULT FALSE,
    active           BOOLEAN        NOT NULL DEFAULT TRUE,
    created_at       TIMESTAMPTZ    NOT NULL DEFAULT NOW()
);

CREATE TABLE erp.plan_radius_attributes (
    id        UUID PRIMARY KEY,
    plan_id   UUID         NOT NULL REFERENCES erp.plans(id) ON DELETE CASCADE,
    attribute VARCHAR(120) NOT NULL,
    op        VARCHAR(2)   NOT NULL DEFAULT ':=' CHECK (op IN (':=', '=', '+=')),
    value     VARCHAR(255) NOT NULL
);
CREATE INDEX idx_plan_radius_attrs_plan ON erp.plan_radius_attributes (plan_id);

CREATE TABLE erp.contracts (
    id                       UUID PRIMARY KEY,
    customer_id              UUID        NOT NULL REFERENCES erp.customers(id),
    installation_address_id  UUID        NOT NULL REFERENCES erp.customer_addresses(id),
    plan_id                  UUID        NOT NULL REFERENCES erp.plans(id),
    billing_day              SMALLINT    NOT NULL CHECK (billing_day BETWEEN 1 AND 28),
    status                   VARCHAR(20) NOT NULL CHECK (status IN ('DRAFT', 'ACTIVE', 'BLOCKED', 'CANCELED')),
    days_to_block_after_due  SMALLINT    NOT NULL DEFAULT 5 CHECK (days_to_block_after_due >= 0),
    start_date               DATE        NOT NULL,
    canceled_at              DATE,
    created_at               TIMESTAMPTZ NOT NULL DEFAULT NOW()
);
CREATE INDEX idx_contracts_customer ON erp.contracts (customer_id);
CREATE INDEX idx_contracts_status ON erp.contracts (status);

-- -----------------------------------------------------------------------------
-- 5. Rede: Credenciais PPPoE/IPoE e Concentradores NAS (Módulo network)
-- -----------------------------------------------------------------------------
CREATE TABLE erp.access_credentials (
    id                 UUID PRIMARY KEY,
    contract_id        UUID         NOT NULL UNIQUE REFERENCES erp.contracts(id) ON DELETE CASCADE,
    auth_mode          VARCHAR(10)  NOT NULL CHECK (auth_mode IN ('PPPOE', 'IPOE')),
    username           VARCHAR(128) NOT NULL UNIQUE,
    password_encrypted TEXT,
    static_ipv4        VARCHAR(32),
    enabled            BOOLEAN      NOT NULL DEFAULT TRUE,
    created_at         TIMESTAMPTZ  NOT NULL DEFAULT NOW()
);

CREATE TABLE erp.nas_devices (
    id               UUID PRIMARY KEY,
    name             VARCHAR(100) NOT NULL,
    ip_address       VARCHAR(64)  NOT NULL UNIQUE,
    secret_encrypted TEXT         NOT NULL,
    coa_port         INTEGER      NOT NULL DEFAULT 3799 CHECK (coa_port BETWEEN 1 AND 65535),
    nas_type         VARCHAR(40)  NOT NULL DEFAULT 'other',
    description      VARCHAR(255),
    active           BOOLEAN      NOT NULL DEFAULT TRUE,
    created_at       TIMESTAMPTZ  NOT NULL DEFAULT NOW()
);

-- -----------------------------------------------------------------------------
-- 6. Financeiro & Idempotência de Webhooks (Módulo billing)
-- -----------------------------------------------------------------------------
CREATE TABLE erp.invoices (
    id                     UUID PRIMARY KEY,
    contract_id            UUID           NOT NULL REFERENCES erp.contracts(id),
    due_date               DATE           NOT NULL,
    amount                 NUMERIC(10, 2) NOT NULL CHECK (amount >= 0),
    status                 VARCHAR(20)    NOT NULL CHECK (status IN ('PENDING', 'PAID', 'OVERDUE', 'CANCELED')),
    paid_at                TIMESTAMPTZ,
    payment_method         VARCHAR(20)    CHECK (payment_method IN ('MANUAL', 'PIX', 'BOLETO')),
    external_gateway       VARCHAR(40),
    external_charge_id     VARCHAR(120),
    pix_payload            TEXT,
    payment_url            TEXT,
    manual_settlement_note TEXT,
    created_at             TIMESTAMPTZ    NOT NULL DEFAULT NOW()
);
CREATE INDEX idx_invoices_contract ON erp.invoices (contract_id);
CREATE INDEX idx_invoices_status_due ON erp.invoices (status, due_date);

CREATE TABLE erp.webhook_events (
    id          UUID PRIMARY KEY,
    gateway     VARCHAR(40)  NOT NULL,
    event_id    VARCHAR(160) NOT NULL,
    payload     TEXT         NOT NULL,
    received_at TIMESTAMPTZ  NOT NULL DEFAULT NOW(),
    CONSTRAINT uq_webhook_gateway_event UNIQUE (gateway, event_id)
);

-- =============================================================================
-- 7. Schema `radius` (Compatível 100% com FreeRADIUS 3.2 rlm_sql_postgresql)
-- =============================================================================
CREATE TABLE radius.radacct (
    RadAcctId           BIGSERIAL PRIMARY KEY,
    AcctSessionId       TEXT NOT NULL,
    AcctUniqueId        TEXT NOT NULL UNIQUE,
    UserName            TEXT,
    Realm               TEXT,
    NASIPAddress        INET NOT NULL,
    NASPortId           TEXT,
    NASPortType         TEXT,
    AcctStartTime       TIMESTAMPTZ,
    AcctUpdateTime      TIMESTAMPTZ,
    AcctStopTime        TIMESTAMPTZ,
    AcctInterval        BIGINT,
    AcctSessionTime     BIGINT,
    AcctAuthentic       TEXT,
    ConnectInfo_start   TEXT,
    ConnectInfo_stop    TEXT,
    AcctInputOctets     BIGINT,
    AcctOutputOctets    BIGINT,
    CalledStationId     TEXT,
    CallingStationId    TEXT,
    AcctTerminateCause  TEXT,
    ServiceType         TEXT,
    FramedProtocol      TEXT,
    FramedIPAddress     INET,
    FramedIPv6Address   INET,
    FramedIPv6Prefix    INET,
    FramedInterfaceId   TEXT,
    DelegatedIPv6Prefix INET,
    Class               TEXT
);
CREATE INDEX radacct_active_session_idx ON radius.radacct (AcctUniqueId) WHERE AcctStopTime IS NULL;
CREATE INDEX radacct_active_user_idx ON radius.radacct (UserName) WHERE AcctStopTime IS NULL;
CREATE INDEX radacct_bulk_close ON radius.radacct (NASIPAddress, AcctStartTime) WHERE AcctStopTime IS NULL;
CREATE INDEX radacct_start_user_idx ON radius.radacct (AcctStartTime, UserName);
CREATE INDEX radacct_class_idx ON radius.radacct (Class);

CREATE TABLE radius.radcheck (
    id        SERIAL PRIMARY KEY,
    UserName  TEXT       NOT NULL DEFAULT '',
    Attribute TEXT       NOT NULL DEFAULT '',
    op        VARCHAR(2) NOT NULL DEFAULT '==',
    Value     TEXT       NOT NULL DEFAULT ''
);
CREATE INDEX radcheck_username ON radius.radcheck (UserName, Attribute);

CREATE TABLE radius.radgroupcheck (
    id        SERIAL PRIMARY KEY,
    GroupName TEXT       NOT NULL DEFAULT '',
    Attribute TEXT       NOT NULL DEFAULT '',
    op        VARCHAR(2) NOT NULL DEFAULT '==',
    Value     TEXT       NOT NULL DEFAULT ''
);
CREATE INDEX radgroupcheck_groupname ON radius.radgroupcheck (GroupName, Attribute);

CREATE TABLE radius.radgroupreply (
    id        SERIAL PRIMARY KEY,
    GroupName TEXT       NOT NULL DEFAULT '',
    Attribute TEXT       NOT NULL DEFAULT '',
    op        VARCHAR(2) NOT NULL DEFAULT '=',
    Value     TEXT       NOT NULL DEFAULT ''
);
CREATE INDEX radgroupreply_groupname ON radius.radgroupreply (GroupName, Attribute);

CREATE TABLE radius.radreply (
    id        SERIAL PRIMARY KEY,
    UserName  TEXT       NOT NULL DEFAULT '',
    Attribute TEXT       NOT NULL DEFAULT '',
    op        VARCHAR(2) NOT NULL DEFAULT '=',
    Value     TEXT       NOT NULL DEFAULT ''
);
CREATE INDEX radreply_username ON radius.radreply (UserName, Attribute);

CREATE TABLE radius.radusergroup (
    id        SERIAL PRIMARY KEY,
    UserName  TEXT    NOT NULL DEFAULT '',
    GroupName TEXT    NOT NULL DEFAULT '',
    priority  INTEGER NOT NULL DEFAULT 0
);
CREATE INDEX radusergroup_username ON radius.radusergroup (UserName);

CREATE TABLE radius.radpostauth (
    id               BIGSERIAL PRIMARY KEY,
    username         TEXT        NOT NULL,
    pass             TEXT,
    reply            TEXT,
    CalledStationId  TEXT,
    CallingStationId TEXT,
    authdate         TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    Class            TEXT
);
CREATE INDEX radpostauth_username_idx ON radius.radpostauth (username);
CREATE INDEX radpostauth_class_idx ON radius.radpostauth (Class);

CREATE TABLE radius.nas (
    id          SERIAL PRIMARY KEY,
    nasname     TEXT    NOT NULL UNIQUE,
    shortname   TEXT    NOT NULL,
    type        TEXT    NOT NULL DEFAULT 'other',
    ports       INTEGER,
    secret      TEXT    NOT NULL,
    server      TEXT,
    community   TEXT,
    description TEXT
);
CREATE INDEX nas_nasname ON radius.nas (nasname);

CREATE TABLE radius.nasreload (
    NASIPAddress INET PRIMARY KEY,
    ReloadTime   TIMESTAMPTZ NOT NULL
);

-- =============================================================================
-- 8. Seed Inicial do Perfil Padrão de Bloqueio (`BLOQUEADO`)
-- =============================================================================
INSERT INTO erp.plans (id, code, name, download_kbps, upload_kbps, monthly_price, is_block_profile, active)
VALUES ('00000000-0000-0000-0000-000000000001', 'BLOQUEADO', 'Perfil de Bloqueio (Inadimplência)', 128, 128, 0.00, TRUE, TRUE);

INSERT INTO erp.plan_radius_attributes (id, plan_id, attribute, op, value)
VALUES ('00000000-0000-0000-0000-000000000002', '00000000-0000-0000-0000-000000000001', 'Framed-Pool', ':=', 'pool_bloqueio');

INSERT INTO radius.radgroupreply (GroupName, Attribute, op, Value)
VALUES ('BLOQUEADO', 'Framed-Pool', ':=', 'pool_bloqueio');

-- =============================================================================
-- 9. Aplicação Automática de Menor Privilégio para o Usuário do FreeRADIUS
-- =============================================================================
DO $$
BEGIN
    IF EXISTS (SELECT FROM pg_catalog.pg_roles WHERE rolname = '${radius_db_user}') THEN
        EXECUTE 'GRANT USAGE ON SCHEMA radius TO ' || quote_ident('${radius_db_user}');
        EXECUTE 'GRANT SELECT ON radius.nas, radius.nasreload, radius.radcheck, radius.radreply, radius.radgroupcheck, radius.radgroupreply, radius.radusergroup TO ' || quote_ident('${radius_db_user}');
        EXECUTE 'GRANT SELECT, INSERT, UPDATE ON radius.radacct, radius.radpostauth TO ' || quote_ident('${radius_db_user}');
        EXECUTE 'GRANT USAGE, SELECT ON SEQUENCE radius.radacct_radacctid_seq, radius.radpostauth_id_seq TO ' || quote_ident('${radius_db_user}');
    END IF;
END
$$;
