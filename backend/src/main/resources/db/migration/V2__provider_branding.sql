-- =============================================================================
-- V2: Identidade Visual do Provedor (Nome + Logotipos Tema Claro e Tema Escuro)
-- =============================================================================

CREATE TABLE erp.provider_settings (
    id                      SMALLINT PRIMARY KEY CHECK (id = 1),
    provider_name           VARCHAR(120) NOT NULL DEFAULT 'Provedor',
    logo_only_header        BOOLEAN      NOT NULL DEFAULT FALSE,
    light_logo_bytes        BYTEA,
    light_logo_content_type VARCHAR(40),
    dark_logo_bytes         BYTEA,
    dark_logo_content_type  VARCHAR(40),
    updated_at              TIMESTAMPTZ  NOT NULL DEFAULT NOW()
);

INSERT INTO erp.provider_settings (id, provider_name, logo_only_header)
VALUES (1, 'Provedor', FALSE)
ON CONFLICT (id) DO NOTHING;
