# The same design on Kubernetes

The results in the Medium post were first measured on Amazon EKS with CloudNativePG and Argo CD; this Docker lab
reproduces them. On Kubernetes the pieces map like this:

| Docker lab | Kubernetes |
|---|---|
| `us-db`, `apac-db`, `eu-db` containers | one CloudNativePG `Cluster` per region, each with its own storage class / volume |
| `sql/init.sh` + `sql/schema.sql` | `bootstrap.initdb` for the database and owner; a schema `Job` (Argo CD `PostSync` hook) for tables, seeds and foreign keys, idempotent |
| `pgdog` container + `pgdog/pgdog.toml` | PgDog Helm chart (`helm.pgdog.dev`), values rendered into `pgdog.toml`; set `restartOnConfigChange: true` so config changes roll the pod |
| `pgdog/users.toml` | a Kubernetes Secret created outside Git |
| `docker compose stop eu-db` | CloudNativePG fencing: `cnpg.io/fencedInstances` annotation on the Cluster |

Two lessons from the Kubernetes run that this lab cannot show:

1. **Render with the same Helm your GitOps controller uses.** PgDog chart v0.98 renders an `omnishardedTables` list with
   `toToml`. The Helm bundled with Argo CD v2.9 wrote an error string into `pgdog.toml` instead, and PgDog refused to start.
   Unlisted tables are omnisharded by default, so `omnishardedSticky: true` was enough.
2. **One PgDog pod drops every client connection on restart.** Run two or more replicas with a disruption budget,
   and make clients retry.
