# Migration Path: Moving Raw Out of Postgres

For when the warehouse outgrows "Postgres does everything" and raw bulk
needs to move to object storage. Four phases, zero flag days. Readers never
see an inconsistent state.

## Phase 1 — Parallel write

- Keep writing raw to Postgres exactly as today.
- Add a second writer: every raw batch also lands in the object-store raw
  layer (same rows, same grain).
- No reader changes. The new raw layer is write-only for now.

## Phase 2 — Parity validation

- Run the modeling processor against **both** raw stores and diff the
  derived outputs (row counts, checksums on key aggregates).
- Fix discrepancies until the outputs match for at least two full periods.
- This is the phase people skip. Don't skip it.

## Phase 3 — Switch modeling to the new raw store

- Point the modeling processor at the object-store raw layer.
- Keep the Postgres raw writes running as a fallback for one more period.
- Serving layer is untouched — it can't tell the difference, because
  modeling is a pure function of raw.

## Phase 4 — Retire Postgres raw

- Stop writing raw to Postgres.
- Drop (or archive) the old raw/stage tables once retention policy allows.
- Postgres now holds only the serving layer: small, precomputed, API-shaped.

## Why this works

Each phase is independently reversible, and at no point do readers see a
partial state: phase 1–2 change nothing readers touch, phase 3 swaps an
input the serving layer can't observe, phase 4 removes what nothing reads
anymore.
