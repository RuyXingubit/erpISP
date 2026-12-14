-- =============================================================================
-- V3: Arquitetura Orientada a Eventos — Setores, Ativação na 1ª Conexão,
--     Regimes de Cobrança, Descontos, Eventos de Rede e Atendimentos
-- =============================================================================

-- -----------------------------------------------------------------------------
-- 1. Setores por operador em erp.users
-- -----------------------------------------------------------------------------
ALTER TABLE erp.users
    ADD COLUMN departments VARCHAR(160) NOT NULL DEFAULT 'ATENDIMENTO';

UPDATE erp.users SET departments = 'ATENDIMENTO,TECNICO,FINANCEIRO,RETENCAO' WHERE role = 'ADMIN';
UPDATE erp.users SET departments = 'FINANCEIRO' WHERE role = 'FINANCEIRO';
UPDATE erp.users SET departments = 'ATENDIMENTO,TECNICO' WHERE role = 'SUPORTE';

-- -----------------------------------------------------------------------------
-- 2. Contratos: PENDING_ACTIVATION, modalidades/ciclos de cobrança e activated_at
-- -----------------------------------------------------------------------------
UPDATE erp.contracts
SET status = 'PENDING_ACTIVATION'
WHERE status = 'DRAFT';

DO $$
DECLARE
    r RECORD;
BEGIN
    FOR r IN
        SELECT conname
        FROM pg_constraint
        WHERE conrelid = 'erp.contracts'::regclass
          AND contype = 'c'
          AND pg_get_constraintdef(oid) LIKE '%DRAFT%'
    LOOP
        EXECUTE format('ALTER TABLE erp.contracts DROP CONSTRAINT %I', r.conname);
    END LOOP;
END $$;

ALTER TABLE erp.contracts
    ADD CONSTRAINT contracts_status_check
        CHECK (status IN ('PENDING_ACTIVATION', 'ACTIVE', 'BLOCKED', 'CANCELED'));

ALTER TABLE erp.contracts
    ADD COLUMN billing_timing     VARCHAR(16) NOT NULL DEFAULT 'POSTPAID'
        CHECK (billing_timing IN ('POSTPAID', 'PREPAID')),
    ADD COLUMN billing_cycle_mode VARCHAR(16) NOT NULL DEFAULT 'CLOSED_MONTH'
        CHECK (billing_cycle_mode IN ('CLOSED_MONTH', 'OPEN_MONTH')),
    ADD COLUMN activated_at       TIMESTAMPTZ;

UPDATE erp.contracts
SET activated_at = created_at
WHERE status IN ('ACTIVE', 'BLOCKED') AND activated_at IS NULL;

-- -----------------------------------------------------------------------------
-- 3. Faturas: período de referência, bruto/desconto e idempotência por ciclo
-- -----------------------------------------------------------------------------
ALTER TABLE erp.invoices
    ADD COLUMN period_start     DATE,
    ADD COLUMN period_end       DATE,
    ADD COLUMN gross_amount     NUMERIC(10, 2),
    ADD COLUMN discount_amount  NUMERIC(10, 2) NOT NULL DEFAULT 0.00 CHECK (discount_amount >= 0),
    ADD COLUMN discount_summary VARCHAR(255);

UPDATE erp.invoices
SET gross_amount = amount
WHERE gross_amount IS NULL;

ALTER TABLE erp.invoices
    ALTER COLUMN gross_amount SET NOT NULL;

CREATE UNIQUE INDEX uq_invoices_contract_period
    ON erp.invoices (contract_id, period_start)
    WHERE status <> 'CANCELED' AND period_start IS NOT NULL;

-- -----------------------------------------------------------------------------
-- 4. Descontos concedidos ao contrato (consumidos na próxima fatura)
-- -----------------------------------------------------------------------------
CREATE TABLE erp.contract_discounts (
    id                       UUID PRIMARY KEY,
    contract_id              UUID           NOT NULL REFERENCES erp.contracts(id),
    source_ticket_request_id UUID           UNIQUE,
    discount_type            VARCHAR(16)    NOT NULL CHECK (discount_type IN ('PERCENTAGE', 'FIXED_AMOUNT')),
    discount_value           NUMERIC(10, 2) NOT NULL CHECK (discount_value > 0),
    reason                   VARCHAR(500)   NOT NULL,
    status                   VARCHAR(24)    NOT NULL CHECK (status IN ('PENDING_APPLICATION', 'APPLIED', 'CANCELED')),
    applied_invoice_id       UUID           REFERENCES erp.invoices(id),
    granted_by_email         VARCHAR(180),
    created_at               TIMESTAMPTZ    NOT NULL DEFAULT NOW(),
    applied_at               TIMESTAMPTZ
);

CREATE INDEX idx_contract_discounts_contract_status
    ON erp.contract_discounts (contract_id, status);

-- -----------------------------------------------------------------------------
-- 5. Eventos / Incidentes de Rede
-- -----------------------------------------------------------------------------
CREATE TABLE erp.network_events (
    id               UUID PRIMARY KEY,
    title            VARCHAR(160) NOT NULL,
    description      TEXT,
    affected_target  VARCHAR(160),
    started_at       TIMESTAMPTZ  NOT NULL,
    resolved_at      TIMESTAMPTZ,
    status           VARCHAR(20)  NOT NULL CHECK (status IN ('OPEN', 'RESOLVED')),
    source           VARCHAR(40)  NOT NULL DEFAULT 'MANUAL',
    external_ref     VARCHAR(120),
    created_by_email VARCHAR(180),
    created_at       TIMESTAMPTZ  NOT NULL DEFAULT NOW()
);

CREATE INDEX idx_network_events_status_started
    ON erp.network_events (status, started_at DESC);

-- -----------------------------------------------------------------------------
-- 6. Atendimentos e Encaminhamentos (Support Tickets & Ticket Requests)
-- -----------------------------------------------------------------------------
CREATE TABLE erp.support_tickets (
    id                UUID PRIMARY KEY,
    customer_id       UUID         NOT NULL REFERENCES erp.customers(id),
    contract_id       UUID         NOT NULL REFERENCES erp.contracts(id),
    subject           VARCHAR(160) NOT NULL,
    customer_report   TEXT         NOT NULL,
    resolution_notes  TEXT,
    status            VARCHAR(20)  NOT NULL CHECK (status IN ('OPEN', 'CLOSED')),
    opened_by_user_id UUID         REFERENCES erp.users(id),
    opened_by_name    VARCHAR(160),
    closed_at         TIMESTAMPTZ,
    created_at        TIMESTAMPTZ  NOT NULL DEFAULT NOW()
);

CREATE INDEX idx_support_tickets_contract
    ON erp.support_tickets (contract_id, created_at DESC);

CREATE TABLE erp.ticket_requests (
    id                       UUID PRIMARY KEY,
    version                  BIGINT         NOT NULL DEFAULT 0,
    ticket_id                UUID           NOT NULL REFERENCES erp.support_tickets(id) ON DELETE CASCADE,
    customer_id              UUID           NOT NULL REFERENCES erp.customers(id),
    contract_id              UUID           NOT NULL REFERENCES erp.contracts(id),
    request_type             VARCHAR(24)    NOT NULL CHECK (request_type IN ('DISCOUNT', 'TECH_VISIT', 'TECH_OPINION', 'FINANCIAL_REVIEW', 'CANCELLATION')),
    stage_status             VARCHAR(32)    NOT NULL CHECK (stage_status IN ('PENDING_TECH_OPINION', 'PENDING_FINANCIAL', 'OPEN', 'APPROVED', 'REJECTED', 'COMPLETED', 'RETAINED', 'CANCELED_CONFIRMED')),
    target_department        VARCHAR(24)    NOT NULL CHECK (target_department IN ('ATENDIMENTO', 'TECNICO', 'FINANCEIRO', 'RETENCAO')),
    assigned_user_id         UUID           REFERENCES erp.users(id),
    assigned_user_name       VARCHAR(160),
    requester_notes          TEXT           NOT NULL,
    requested_billing_day    SMALLINT       CHECK (requested_billing_day IS NULL OR requested_billing_day BETWEEN 1 AND 28),
    network_event_id         UUID           REFERENCES erp.network_events(id),
    technical_opinion        TEXT,
    technical_reviewer_name  VARCHAR(160),
    technical_reviewed_at    TIMESTAMPTZ,
    financial_decision_notes TEXT,
    discount_type            VARCHAR(16)    CHECK (discount_type IS NULL OR discount_type IN ('PERCENTAGE', 'FIXED_AMOUNT')),
    discount_value           NUMERIC(10, 2),
    resolved_by_name         VARCHAR(160),
    resolved_at              TIMESTAMPTZ,
    created_at               TIMESTAMPTZ    NOT NULL DEFAULT NOW()
);

CREATE INDEX idx_ticket_requests_dept_stage
    ON erp.ticket_requests (target_department, stage_status, created_at DESC);

CREATE INDEX idx_ticket_requests_assigned
    ON erp.ticket_requests (assigned_user_id, stage_status);
