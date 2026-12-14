# kita-lakehouse

The data-warehouse pattern library for the **kita** micro-SaaS framework
(Keith's Information Technology Architecture).

This repo contains no product code. It is a set of **proven patterns** for
structuring a small-scale data platform — raw → processed → serving layering,
safe bulk-load discipline, a canonical entity universe, and refresh cadence —
plus **parameterized starter templates** you copy into a new project and adapt.

Companion repo: **kita-batch** covers the processor/job shape (ingestion and
modeling workers). This repo covers the *data architecture* those processors
write into.

## Pattern catalog

| # | Pattern | Doc | Template |
|---|---------|-----|----------|
| 1 | Three-layer warehouse: `raw` → `model` → `serve` | [docs/PATTERNS.md](docs/PATTERNS.md#1-layering-raw--model--serve) | [templates/01_three_layer_skeleton.sql](templates/01_three_layer_skeleton.sql) |
| 2 | Stage-then-merge bulk loads (land → validate → merge) | [docs/PATTERNS.md](docs/PATTERNS.md#2-the-staging-pattern) | [templates/02_stage_then_merge.sql](templates/02_stage_then_merge.sql) |
| 3 | Canonical entity-universe table + scheduled refresh | [docs/PATTERNS.md](docs/PATTERNS.md#3-the-entity-universe-pattern) | [templates/03_entity_universe.sql](templates/03_entity_universe.sql) |
| 4 | Time-partition the big fact tables | [docs/PATTERNS.md](docs/PATTERNS.md#4-partitioning) | — (guidance only) |
| 5 | Refresh cadence: separate ingest/model schedules, backfill as a mode | [docs/PATTERNS.md](docs/PATTERNS.md#5-refresh-cadence-patterns) | [templates/04_pipeline_cadence.sql](templates/04_pipeline_cadence.sql) |
| 6 | Cost/complexity heuristics | [docs/PATTERNS.md](docs/PATTERNS.md#6-costcomplexity-heuristics) | — (guidance only) |
| — | Migrating raw out of Postgres with zero flag days | [docs/MIGRATION-PATH.md](docs/MIGRATION-PATH.md) | — |

## How to apply it to a new project

1. **Name your entity.** Every project has one canonical noun
   (products, venues, listings, devices…). That noun drives the universe
   table and every fact table's grain.
2. **Pick your stores.** Default small-scale stack: object storage for raw
   bulk (append-only), an in-process analytical engine for modeling, managed
   Postgres for serving. See the cost heuristics before reaching for a query
   service.
3. **Lay down the three layers** from
   [01_three_layer_skeleton.sql](templates/01_three_layer_skeleton.sql).
   Raw is append-only and immutable; the model layer is a pure function of
   raw; the serve layer holds only precomputed, API-shaped tables.
4. **Create the universe table** from
   [03_entity_universe.sql](templates/03_entity_universe.sql). Every fact
   query joins the universe first. If an entity isn't in the universe, it
   doesn't exist for the product.
5. **Wire every bulk load through stage-then-merge**
   ([02_stage_then_merge.sql](templates/02_stage_then_merge.sql)). API reads
   never touch a stage table.
6. **Register every pipeline in the cadence table**
   ([04_pipeline_cadence.sql](templates/04_pipeline_cadence.sql)) with its
   schedule. Ingestion and modeling are separate pipelines; backfill is a
   mode of the normal processor, not a separate script.

## Placeholder convention

Templates use `__UPPER_SNAKE__` placeholders. Find-replace before running:

| Placeholder | Meaning |
|---|---|
| `__SCHEMA_PREFIX__` | Optional prefix if you namespace per project (often empty) |
| `__ENTITY__` | Your canonical noun, singular (`product`, `venue`) |
| `__ENTITIES__` | Plural (`products`, `venues`) |
| `__SOURCE__` | Upstream source system name (`partner_feed`, `public_api`) |
| `__TARGET_TABLE__` | The canonical table being loaded |
| `__PERIOD__` | Your time grain (`day`, `week`, `month`, `quarter`) |
| `__PK__` | Primary-key column of the target table |

## Design rules (the short version)

- Raw is append-only. Corrections are new snapshots, never updates.
- Modeling is a pure function of raw: re-running from scratch must
  reproduce the serving layer.
- The API never runs analytics queries; it reads small precomputed tables.
- One universe table, one definition of "what exists." Access tiers are
  boolean flags on the universe, not joins.
- Validate in the stage, merge to the target. Never the reverse.
- Readers always see a consistent snapshot (atomic appends, or
  TRUNCATE+reload / upsert inside one transaction).

## Provenance

Distilled from a production data platform that ran this architecture for
multiple years: multi-GB raw holdings in object storage modeled down to
tens of MB of serving tables, nightly ingestion, weekly universe rebuilds,
sub-$5/mo infra. Domain specifics removed; the machinery kept.

## License

Apache-2.0. See [LICENSE](LICENSE) and [NOTICE](NOTICE).
If you build on kita-lakehouse, keep the NOTICE with your copy.

kita-lakehouse is part of [kita](https://github.com/cunicopia-dev/kita), a kit of small parts for building micro-SaaS.
