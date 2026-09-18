-- ============================================================================
-- kita-lakehouse template 03: canonical entity-universe table
--
-- One table, one definition of "which entities exist and what can touch them."
-- Every fact query joins the universe first. Refreshed on a schedule by the
-- stored function below (upsert: no window where the universe is empty).
-- Find-replace the __PLACEHOLDERS__ (legend in README.md).
-- ============================================================================

CREATE TABLE IF NOT EXISTS __ENTITIES___universe (
    -- canonical key for the entity
    __ENTITY___id       TEXT PRIMARY KEY,
    display_name       TEXT,

    -- classification for filtering / grouping
    category           TEXT,

    -- ranking, recomputed each refresh from the fact tables
    rank_metric        NUMERIC,              -- ordering key (volume, revenue…)
    rank_position      INTEGER,              -- 1 = top

    -- access flags: booleans, not joins. Add/remove to taste.
    is_public          BOOLEAN NOT NULL DEFAULT false,
    is_premium         BOOLEAN NOT NULL DEFAULT false,

    -- maintenance
    data_quality_score INTEGER NOT NULL DEFAULT 100,
    last_updated       TIMESTAMPTZ NOT NULL DEFAULT now()
);

-- Partial indexes make tier filtering a scan of the flag, not a join.
CREATE INDEX IF NOT EXISTS __ENTITIES___universe_public_idx
    ON __ENTITIES___universe (__ENTITY___id) WHERE is_public;
CREATE INDEX IF NOT EXISTS __ENTITIES___universe_premium_idx
    ON __ENTITIES___universe (__ENTITY___id) WHERE is_premium;
CREATE INDEX IF NOT EXISTS __ENTITIES___universe_rank_idx
    ON __ENTITIES___universe (rank_position);

-- ----------------------------------------------------------------------------
-- Refresh function: recompute rankings from the fact tables, upsert.
-- Run weekly (or per __PERIOD__) from the scheduler / kita-batch.
-- ----------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION refresh___ENTITIES___universe()
RETURNS INTEGER
LANGUAGE plpgsql
AS $$
DECLARE
    v_rows INTEGER;
BEGIN
    -- Replace the SELECT below with your ranking query over the fact tables.
    -- It must return: id, display_name, category, rank_metric, is_public, is_premium.
    WITH ranked AS (
        SELECT
            f.__ENTITY___id                        AS id,
            max(f.display_name)                   AS display_name,
            max(f.category)                       AS category,
            sum(f.metric_a)                       AS rank_metric,
            bool_or(f.is_public_source)           AS is_public,
            bool_or(f.is_premium_source)          AS is_premium
        FROM __SCHEMA_PREFIX__model.__ENTITIES___by_period f
        WHERE f.period >= to_char(now() - interval '90 days', 'YYYY-"Q"Q')
        GROUP BY f.__ENTITY___id
    ),
    ordered AS (
        SELECT *, row_number() OVER (ORDER BY rank_metric DESC NULLS LAST) AS rn
        FROM ranked
    )
    INSERT INTO __ENTITIES___universe AS u
        (__ENTITY___id, display_name, category, rank_metric, rank_position,
         is_public, is_premium, last_updated)
    SELECT id, display_name, category, rank_metric, rn,
           is_public, is_premium, now()
    FROM ordered
    ON CONFLICT (__ENTITY___id) DO UPDATE SET
        display_name       = EXCLUDED.display_name,
        category           = EXCLUDED.category,
        rank_metric        = EXCLUDED.rank_metric,
        rank_position      = EXCLUDED.rank_position,
        is_public          = EXCLUDED.is_public,
        is_premium         = EXCLUDED.is_premium,
        last_updated       = now();

    GET DIAGNOSTICS v_rows = ROW_COUNT;
    RETURN v_rows;
END;
$$;

-- Usage from the scheduler:
-- SELECT refresh___ENTITIES___universe();
