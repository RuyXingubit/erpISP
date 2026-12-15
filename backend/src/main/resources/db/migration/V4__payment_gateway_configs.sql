-- =============================================================================
-- V4: Configurações de Gateways de Pagamento (Xingubit Pay PIX COB/COBV)
-- =============================================================================

ALTER TABLE erp.invoices ADD COLUMN IF NOT EXISTS pix_qr_code_image TEXT;

CREATE TABLE erp.payment_gateway_configs (
    gateway_code            VARCHAR(40) PRIMARY KEY,
    enabled                 BOOLEAN NOT NULL DEFAULT FALSE,
    default_gateway         BOOLEAN NOT NULL DEFAULT FALSE,
    base_url_override       VARCHAR(255),
    client_id_encrypted     TEXT,
    client_secret_encrypted TEXT,
    charge_modality         VARCHAR(20) NOT NULL DEFAULT 'COBV'
        CHECK (charge_modality IN ('COB', 'COBV')),
    validity_after_due_days INTEGER NOT NULL DEFAULT 30
        CHECK (validity_after_due_days BETWEEN 1 AND 365),
    fine_percent            NUMERIC(5, 2) NOT NULL DEFAULT 0.00
        CHECK (fine_percent >= 0 AND fine_percent <= 20),
    daily_interest_amount   NUMERIC(10, 2) NOT NULL DEFAULT 0.00
        CHECK (daily_interest_amount >= 0),
    updated_at              TIMESTAMPTZ NOT NULL DEFAULT NOW()
);
