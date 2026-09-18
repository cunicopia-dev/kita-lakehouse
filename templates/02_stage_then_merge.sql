-- ============================================================================
-- kita-lakehouse template 02: stage-then-merge bulk load
--
-- Every bulk load follows land -> validate -> merge. API reads never touch
-- the stage table. Find-replace the __PLACEHOLDERS__ (legend in README.md).
--
-- Two merge strategies included: incremental upsert, and full-refresh
-- TRUNCATE + reload inside one transaction. Pick one per table.
-- ============================================================================

-- ----------------------------------------------------------------------------
-- 1. LAND: create the stage with the same shape as the target
-- ----------------------------------------------------------------------------
CREATE TABLE IF NOT EXISTS __TARGET_TABLE___stage (
    LIKE __TARGET_TABLE__ INCLUDING ALL
);

-- Bulk-load the stage. COPY is 10-100x faster than row-by-row inserts:
-- \copy __TARGET_TABLE___stage FROM '/path/to/batch.csv' WITH (FORMAT csv, HEADER true)

-- ----------------------------------------------------------------------------
-- 2. VALIDATE: check the stage BEFORE touching the target. Abort on failure.
-- ----------------------------------------------------------------------------

-- Row count sanity: stage should hold roughly the expected batch size.
SELECT count(*) AS stage_rows FROM __TARGET_TABLE___stage;
-- Expected: > 0 and within [__MIN_EXPECTED__, __MAX_EXPECTED__] for this batch.

-- Null rate on the primary key: must be zero.
SELECT count(*) AS null_keys
FROM __TARGET_TABLE___stage
WHERE __PK__ IS NULL;
-- Expected: 0. Abort the load if nonzero.

-- Key coverage: every staged key that should already exist, does.
-- (Skip for first-ever load of a table.)
SELECT count(*) AS orphan_keys
FROM __TARGET_TABLE___stage s
LEFT JOIN __TARGET_TABLE__ t USING (__PK__)
WHERE t.__PK__ IS NULL
  AND s.__PK__ IS NOT NULL;
-- Interpret per load: for incremental loads this is the new-key count;
-- for full refreshes it should equal the stage row count.

-- Duplicate keys inside the stage itself: must be zero for upsert merges.
SELECT __PK__, count(*) AS n
FROM __TARGET_TABLE___stage
GROUP BY __PK__
HAVING count(*) > 1;
-- Expected: no rows. Abort the load if any appear.

-- ----------------------------------------------------------------------------
-- 3a. MERGE (incremental): upsert into the target
-- ----------------------------------------------------------------------------
-- INSERT INTO __TARGET_TABLE__
-- SELECT * FROM __TARGET_TABLE___stage
-- ON CONFLICT (__PK__) DO UPDATE SET
--     -- list every mutable column explicitly; never blindly overwrite:
--     col_a      = EXCLUDED.col_a,
--     col_b      = EXCLUDED.col_b,
--     updated_at = now();

-- ----------------------------------------------------------------------------
-- 3b. MERGE (full refresh): TRUNCATE + reload inside one transaction
-- ----------------------------------------------------------------------------
-- Readers never see an empty table: the swap is atomic.
-- BEGIN;
-- TRUNCATE __TARGET_TABLE__;
-- INSERT INTO __TARGET_TABLE__ SELECT * FROM __TARGET_TABLE___stage;
-- COMMIT;

-- ----------------------------------------------------------------------------
-- 4. CLEAN: drop the stage (or keep it for one period for forensics)
-- ----------------------------------------------------------------------------
-- DROP TABLE IF EXISTS __TARGET_TABLE___stage;
