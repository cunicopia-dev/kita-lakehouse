# Data Warehouse Patterns

Distilled from a production data platform: an object-storage raw layer
migration, a Postgres warehouse, and an entity-universe design. Domain
generalized away — the patterns are infrastructure, not subject matter.

## 1. Layering: raw → model → serve

Three layers, three different stores, one direction of data flow:

```
INGEST                 MODEL                  SERVE
source-system exports  object storage /       analytical engine       managed Postgres
(raw bulk)             table format            (in-process)            API-ready
                       raw.<source_table>     derived tables          precomputed tables
                       partitioned by         (pure function          (small, shaped for
                       <period>               of raw)                 the API)
```

**Rules:**

- **Raw is append-only and immutable.** Parsers write parsed-but-untransformed
  rows to the raw layer. Nothing downstream ever mutates raw; corrections are
  new snapshots. (A table format with snapshot isolation and atomic appends
  gives you this for free; at ~10GB scale, managed object-store tables beat
  self-run compaction.)
- **Modeling is a pure function of raw.** The modeling processor reads raw,
  runs SQL, writes derived tables. Re-running it from scratch must reproduce
  the serving layer — that property is what makes the serving layer safe to
  rebuild.
- **Serving holds only precomputed, API-shaped tables.** The API never runs
  analytics queries; it reads small pre-aggregated tables. This is what takes
  a warehouse from GBs of raw bulk per period down to MBs of serving tables,
  and ends compute contention between analytics and the API on one instance.

**When Postgres is the whole warehouse** (the pre-lakehouse state): land into
`*_stage` tables, then merge into the canonical tables. The stage tables are
the poor-man's raw layer — same rule: never let API reads touch a stage table.

## 2. The staging pattern

Every bulk load follows land → validate → merge:

1. `CREATE TABLE <target>_stage` with the same shape as the target (or
   `CREATE TABLE ... AS` for derived stages).
2. Bulk-load the stage (COPY is 10–100× faster than row-by-row inserts).
3. Validate against the stage (row counts, null rates, key coverage)
   *before* touching the target.
4. Merge: `INSERT ... ON CONFLICT DO UPDATE` for incremental loads, or
   TRUNCATE + reload inside one transaction for full-refresh tables.

Template: [../templates/02_stage_then_merge.sql](../templates/02_stage_then_merge.sql)

## 3. The entity-universe pattern

**Problem:** every query needs to know "which entities exist and which am I
allowed to touch." Scattering that logic across queries is how you get a
dozen different definitions of "the universe."

**Pattern:** one canonical universe table, refreshed on a schedule, that every
downstream query joins against:

- **Refresh is a stored function** (e.g. `refresh_entity_universe()`), run
  weekly by the scheduler. It upserts rankings from the fact tables —
  `ON CONFLICT` means no delete-then-insert window where the universe is
  empty.
- **Access tiers are boolean flags, not joins.** Filtering to a tier is a
  `WHERE` on a partial index, not a join to a tiers table.
- **Every fact query starts from the universe.** If an entity isn't in the
  universe, it doesn't exist for the product — one definition, one place.

Template: [../templates/03_entity_universe.sql](../templates/03_entity_universe.sql)

## 4. Partitioning

- **Time-partition the big fact tables.** Partition on the column you always
  filter (the period grain). Partition pruning is the single cheapest query
  accelerator available.
- **Small dimensions stay unpartitioned** (source metadata, entity attributes).
- At Postgres scale, prefer declarative partitioning or, for append-mostly
  bulk loads, separate per-period tables merged through a view.

## 5. Refresh cadence patterns

| Cadence | What | Mechanism |
|---|---|---|
| seconds – minutes | Poll source for new items | Poller worker, conditional fetch (ETag) |
| Nightly | Ingest period's raw data | Batch job → raw layer append (atomic) |
| Weekly | Rebuild universe + rankings | Stored function, upsert |
| Weekly / per-period | Re-run modeling | Modeling processor, raw → serving |
| On demand | Backfill history | Same ingestion processor, `mode='backfill'` |

**Rules:**

- Ingestion and modeling are **separate processors, separately schedulable**.
  Ingest nightly; model weekly. A modeling bug never blocks ingestion.
- Backfill is a **mode of the normal processor**, not a separate script.
  Same code path, `mode='backfill'`, different date range.
- Readers always see a consistent snapshot: atomic appends in the raw layer,
  TRUNCATE+reload inside one transaction (or upsert) in Postgres.
- Moving raw out of Postgres later: parallel-write both stores, validate
  parity, switch modeling to the new raw store, then stop writing raw to
  Postgres. Four phases, zero flag days — see
  [MIGRATION-PATH.md](MIGRATION-PATH.md).

Template: [../templates/04_pipeline_cadence.sql](../templates/04_pipeline_cadence.sql)

## 6. Cost/complexity heuristics

- Managed-Postgres storage is roughly an order of magnitude more expensive
  than object storage. Move raw bulk to object storage; keep only serving
  tables in Postgres.
- For analytics under ~10GB, **an in-process analytical engine beats a
  serverless query service** on cost, latency, and debuggability. One process,
  no distributed system to operate.
- Managed table formats beat self-managed compaction at small scale —
  operational simplicity dominates cost deltas measured in cents.
- Example success criteria from the source platform: infra cost under
  $5/mo, full modeling run under 5 minutes, under an hour of human
  maintenance per period, zero data loss.
