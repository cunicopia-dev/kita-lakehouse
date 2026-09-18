-- ============================================================================
-- kita-lakehouse template 04: pipeline cadence table
--
-- Every pipeline in the project registers here with its schedule. The
-- scheduler (cron, kita-batch dispatcher, etc.) reads this table; humans
-- read it to answer "what runs, when, and did it work."
--
-- Rules this table enforces:
--   - Ingestion and modeling are SEPARATE pipelines, separately schedulable.
--   - Backfill is a MODE of the normal pipeline (mode='backfill'), not a
--     separate script — one row, one code path.
-- ============================================================================

CREATE TABLE IF NOT EXISTS pipeline_cadence (
    pipeline_name  TEXT PRIMARY KEY,   -- e.g. 'ingest___SOURCE__', 'model_weekly'
    kind           TEXT NOT NULL,      -- 'ingest' | 'model' | 'universe' | 'poller'
    cadence        TEXT NOT NULL,      -- human + machine: 'nightly 02:00', 'weekly Sun 03:00', 'every 5 min'
    cron_expr      TEXT,               -- machine-readable schedule (cron format)
    last_run_at    TIMESTAMPTZ,
    last_status    TEXT,               -- 'ok' | 'failed' | 'running' | 'never'
    last_row_count INTEGER,           -- rows written/emitted, for drift detection
    next_run_at    TIMESTAMPTZ,
    owner          TEXT,               -- who gets paged
    notes          TEXT
);

-- Starter rows for a typical project. Adjust names/cadences, keep the shape.
INSERT INTO pipeline_cadence
    (pipeline_name, kind, cadence, cron_expr, last_status, owner, notes)
VALUES
    ('poll___SOURCE__', 'poller', 'every 5 min', '*/5 * * * *', 'never',
     '__OWNER__',
     'Conditional fetch (ETag/If-Modified-Since). Writes to raw only.'),
    ('ingest_daily', 'ingest', 'nightly 02:00', '0 2 * * *', 'never',
     '__OWNER__',
     'Batch job: source -> raw layer append (atomic). mode=backfill for history.'),
    ('universe_weekly', 'universe', 'weekly Sun 03:00', '0 3 * * 0', 'never',
     '__OWNER__',
     'SELECT refresh___ENTITIES___universe(). Upsert, never delete-then-insert.'),
    ('model_weekly', 'model', 'weekly Sun 04:00', '0 4 * * 0', 'never',
     '__OWNER__',
     'Modeling processor: raw -> model -> serve. Pure function of raw; safe to re-run.')
ON CONFLICT (pipeline_name) DO NOTHING;

-- The scheduler updates these columns after each run:
-- UPDATE pipeline_cadence
-- SET last_run_at = now(), last_status = 'ok', last_row_count = __N__,
--     next_run_at = now() + interval '1 day'
-- WHERE pipeline_name = 'ingest_daily';
