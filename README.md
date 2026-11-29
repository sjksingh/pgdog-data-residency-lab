# pgdog-data-residency-lab

Keep each customer's data in its home region with **PostgreSQL + [PgDog](https://github.com/pgdogdev/pgdog)**, and prove it.
Reproducible Docker lab (PostgreSQL 17.5, PgDog v0.1.66) with real captured results.
Companion repo to the Medium post **[Keeping Customer Data in Its Region with PgDog: The Router Is Not the Boundary](https://medium.com/@sjksingh/keeping-customer-data-in-its-region-with-pgdog-the-router-is-not-the-boundary-d8aa22f67333)** (Part 1 of the data-residency series).
Part 2, splitting a live database into these regions with zero downtime: [657 Milliseconds, Zero Errors](https://medium.com/@sjksingh/657-milliseconds-zero-errors-splitting-a-live-postgres-database-into-three-regions-with-pgdog-5648c9373d65) · repo [pgdog-online-reshard-lab](https://github.com/sjksingh/pgdog-online-reshard-lab).

![PgDog refuses what it cannot route; the database stops what slips past](graphics/01-routing-and-guards.png)

## The use case

A customer fills out a security questionnaire. Their answers must be **stored in their region**: US, APAC or EU.
Three PostgreSQL databases stand in for the three regions; PgDog sends every query to exactly one of them, or refuses it.

| Table | PgDog type | Where it lives |
|---|---|---|
| `answers` (customer data) | **sharded** by `region` | only in the customer's home region |
| `questions` (catalogue) | **omnisharded** | identical copy in every region |
| `tenant_directory` (tenant → region, IDs only) | **omnisharded** | identical copy in every region |

Each region database also enforces residency itself: `region NOT NULL`, `CHECK (region = '<this region>')`,
and a composite foreign key `(tenant_id, region) → tenant_directory`. See [`sql/schema.sql`](sql/schema.sql).

## Run it

Needs Docker with Compose v2. Uses under 2.5 GB RAM, publishes no ports.

```bash
git clone https://github.com/sjksingh/pgdog-data-residency-lab.git
cd pgdog-data-residency-lab
docker compose up -d          # 3 × PostgreSQL, 2 × PgDog, 1 client
bash scripts/run-all.sh       # ~3 minutes, writes results/
docker compose down -v        # remove everything
```

Or run one script at a time:

| Script | What it proves | Result in this repo |
|---|---|---|
| [`01-routing.sh`](scripts/01-routing.sh) | which query shapes PgDog routes to one region, refuses, or lets slip to the database | 10 routed, 10 refused, 4 stopped by Postgres constraints, 1 two-region transaction accepted |
| [`02-data-model.sh`](scripts/02-data-model.sh) | directory lookup → write → local join; foreign keys enforce the directory; shared copies identical | all 10 checks as expected; identical checksums on all three databases |
| [`03-update-bug.sh`](scripts/03-update-bug.sh) | **data-loss bug in PgDog v0.1.66** with default settings, and the fix | default config: row deleted on `COMMIT`; fixed config: row kept |
| [`04-region-down.sh`](scripts/04-region-down.sh) | stop the EU database | US/APAC keep working; EU fails closed, no reroute; 1–4 of 6 shared-table reads fail |
| [`05-load.sh`](scripts/05-load.sh) | 60 s write load, three regions at once, driver-style prepared statements | 3,594 tx, 0 failed; per-database counts equal per-region writes exactly; 0 foreign rows |

Captured output: [`results/`](results/).

## The data-loss bug (PgDog v0.1.66)

With the default `rewrite.shard_key = "error"`:

```text
BEGIN;
UPDATE answers SET region = 'us' WHERE region = 'eu' AND ...;
ERROR:  sharding key updates are forbidden
COMMIT;                                   -- succeeds, and the row is gone from every region
```

PgDog moves a row between shards as `DELETE ... RETURNING` on the old shard plus `INSERT` on the new one.
In v0.1.66 the DELETE runs before the rewrite-mode check ([`multi_step/update.rs`, `move_row`](https://github.com/pgdogdev/pgdog/blob/v0.1.66/pgdog/src/frontend/client/query_engine/multi_step/update.rs)),
and the error does not fail the transaction, so `COMMIT` keeps the delete. Reported upstream as [pgdogdev/pgdog#2114](https://github.com/pgdogdev/pgdog/issues/2114).

**Mitigation used here:** `rewrite.shard_key = "ignore"` in [`pgdog/pgdog.toml`](pgdog/pgdog.toml). PgDog forwards the UPDATE unchanged,
the per-region `CHECK` rejects it, and Postgres rolls the transaction back. `scripts/03-update-bug.sh` runs both configs side by side
(`pgdog-default` uses [`pgdog/pgdog-default.toml`](pgdog/pgdog-default.toml), which you should not copy).

## What this lab does not prove

- Real regions or cross-region latency: all containers share one host.
- High availability: one instance per database, one PgDog per config.
- Residency of other copies: backups, WAL archives, CDC streams, search indexes, logs.

The same design on Kubernetes (CloudNativePG + Argo CD) is described in [`k8s/README.md`](k8s/README.md).

## Versions

PgDog v0.1.66 (`ghcr.io/pgdogdev/pgdog:v0.1.66`) · PostgreSQL 17.5 (`postgres:17.5`) · Docker Compose v2.
PgDog is licensed AGPL-3.0; this repo only runs its published image.
