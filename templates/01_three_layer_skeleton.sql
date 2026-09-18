-- ============================================================================
-- kita-lakehouse template 01: three-layer warehouse skeleton
--
-- Lays down the raw -> model -> serve layer skeleton for a new project.
-- Find-replace the __PLACEHOLDERS__ (see README.md for the legend), then run.
--
-- Layer rules (enforced by convention, not by the database):
--   raw   : append-only, immutable. Parsers write parsed-but-untransformed
--           rows. Nothing downstream mutates raw; corrections are new rows.
--   model : pure function of raw. Derived tables the modeling processor
--           (see kita-batch) rebuilds from scratch on demand.
--   serve : precomputed, API-shaped tables only. The API reads here and
--           nowhere else.
-- ============================================================================

-- ----------------------------------------------------------------------------
-- RAW layer: immutable landing zone, partitioned by time grain
-- ----------------------------------------------------------------------------
CREATE SCHEMA IF NOT EXISTS __SCHEMA_PREFIX__raw;

-- One raw table per upstream source. Append-only: no UPDATE/DELETE, ever.
CREATE TABLE IF NOT EXISTS __SCHEMA_PREFIX__raw.__SOURCE___events (
    -- source-system natural key + ingestion metadata
    source_id        TEXT        NOT NULL,   -- natural key from __SOURCE__
    ingested_at      TIMESTAMPTZ NOT NULL DEFAULT now(),
    period           TEXT        NOT NULL,   -- __PERIOD__ bucket, e.g. '2026-Q3'

    -- payload: parsed but untransformed
    payload          JSONB       NOT NULL,

    PRIMARY KEY (source_id, ingested_at)
) PARTITION BY LIST (period);

-- Create the first period partition (repeat per period):
-- CREATE TABLE __SCHEMA_PREFIX__raw.__SOURCE___events_p_2026_q3
--     PARTITION OF __SCHEMA_PREFIX__raw.__SOURCE___events
--     FOR VALUES IN ('2026-Q3');

-- ----------------------------------------------------------------------------
-- MODEL layer: derived tables, rebuilt from raw by the modeling processor
-- ----------------------------------------------------------------------------
CREATE SCHEMA IF NOT EXISTS __SCHEMA_PREFIX__model;

-- Example derived fact table. Grain: one row per __ENTITY__ per __PERIOD__.
-- The modeling processor TRUNCATEs + reloads (or upserts) this from raw.
CREATE TABLE IF NOT EXISTS __SCHEMA_PREFIX__model.__ENTITIES___by_period (
    __ENTITY___id    TEXT        NOT NULL,
    period          TEXT        NOT NULL,
    metric_a        NUMERIC,
    metric_b        NUMERIC,
    computed_at     TIMESTAMPTZ NOT NULL DEFAULT now(),

    PRIMARY KEY (__ENTITY___id, period)
);

-- ----------------------------------------------------------------------------
-- SERVE layer: small, precomputed, API-shaped tables
-- ----------------------------------------------------------------------------
CREATE SCHEMA IF NOT EXISTS __SCHEMA_PREFIX__serve;

-- What the API reads. Denormalized on purpose: one row answers one endpoint.
-- Never run analytics queries against serve; never let the API touch raw/model.
CREATE TABLE IF NOT EXISTS __SCHEMA_PREFIX__serve.__ENTITIES___current (
    __ENTITY___id    TEXT        NOT NULL PRIMARY KEY,
    display_name    TEXT,
    rank_position   INTEGER,
    metric_a        NUMERIC,
    metric_b        NUMERIC,
    updated_at      TIMESTAMPTZ NOT NULL DEFAULT now()
);

-- ----------------------------------------------------------------------------
-- Operational guardrail: revoke write on raw from the API role
-- (adjust role names to your project)
-- ----------------------------------------------------------------------------
-- REVOKE INSERT, UPDATE, DELETE ON ALL TABLES IN SCHEMA __SCHEMA_PREFIX__raw
--     FROM __SCHEMA_PREFIX__api_reader;
-- GRANT SELECT ON ALL TABLES IN SCHEMA __SCHEMA_PREFIX__serve
--     TO __SCHEMA_PREFIX__api_reader;
