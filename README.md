# Link-shorter Helm chart

Reusable Helm chart for the three services in the `CSU-2026-2/Link-shorter`
monorepository. Each service is installed as a separate Helm release and Argo CD
Application while sharing the same chart and PostgreSQL database.

The chart deploys:

- a Kubernetes `Deployment` for the selected component;
- a `ClusterIP` `Service`;
- `/healthz` liveness and `/readyz` readiness probes;
- an optional Gateway API `HTTPRoute`;
- an optional `PodDisruptionBudget`;
- a shared Liquibase migration `Job` executed as an Argo CD `PreSync` hook.

PostgreSQL and Kafka are external dependencies. The database password is read from
the Secret named by `global.database.passwordSecret`; secret values are not stored in
this repository.

## Independent service releases

The same chart is rendered with different values files:

```text
values/link-service.yaml
values/redirect-service.yaml
values/metric-service.yaml
```

The repository contains three example Argo CD Applications in `argocd/`. They use
different release names, so the resulting resources are independent:

```text
Deployment/link-service
Deployment/redirect-service
Deployment/metric-service
```

Changing one service values file updates only that service's release. Changing a
shared template is intentionally validated against all three releases.

The three releases use one common migration image and one common database. Each
release runs the same idempotent Liquibase changelog as its own PreSync Job. Liquibase
coordinates concurrent access with `DATABASECHANGELOGLOCK`.

## Local validation

```bash
helm lint . -f values/link-service.yaml
helm lint . -f values/redirect-service.yaml
helm lint . -f values/metric-service.yaml

helm template link-service . -n link-shorter -f values/link-service.yaml
```

The default `imagePullSecrets` value assumes that the GHCR package is private and
that the cluster already contains a Secret named `ghcr-secret`. Set
`imagePullSecrets: []` for a public package.

## Installation

```bash
helm upgrade --install link-service . \
  --namespace link-shorter \
  --create-namespace \
  --values values/link-service.yaml \
  --wait \
  --timeout 10m
```

Before installation, create the database password Secret in the target namespace:

```bash
kubectl create secret generic link-shorter-db \
  --namespace link-shorter \
  --from-literal=POSTGRES_PASSWORD='use-your-secret-manager-instead'
```

For a public endpoint, configure `httpRoute.enabled`, the existing Gateway name,
listener name and hostname in an environment-specific values file. The Gateway,
TLS certificate and DNS record are managed outside this chart.

## CI/CD flow

`Link-shorter` owns the application workflow. On pull requests it runs Go tests,
`go vet`, `go build` and Docker builds without publishing images. After a merge to
`main` it:

1. publishes the API and Liquibase images to GHCR with the immutable tag
   `sha-<commit>`;
2. creates the same Git tag in the source repository;
3. opens an automated PR in `CSU-2026-2/Link-shorter-helm` updating both image tags.

The Helm repository workflow validates chart changes for all three values files. Merge
the generated image-bump PR to update the Helm source of truth; the corresponding Argo
CD Application then synchronizes only that service. During synchronization, the
migration Job runs before the component Deployment; if the Job fails, Argo CD stops
that sync. This workflow deliberately does not use a kubeconfig or deploy directly
from GitHub Actions.

Required secret in the `Link-shorter` repository:

- `CONFIG_REPO_PATH` — token allowed to read and create branches/PRs in
  `CSU-2026-2/Link-shorter-helm`.

The workflow secret name must be exactly `CONFIG_REPO_PATH`. It is a GitHub PAT,
not a repository URL. `ghcr-secret` and Argo CD repository credentials are separate
Kubernetes credentials and are not GitHub Actions secrets.

The automatically provided `GITHUB_TOKEN` needs `packages: write` and `contents: write`
permissions, which are declared in the workflow.
