# Link-shorter Helm chart

Reusable Helm chart for the three services in the `CSU-2026-2/Link-shorter`
monorepository. Each service is installed as a separate Helm release and Argo CD
Application while sharing the same chart; services declare their own external
dependencies in their values files.

The chart deploys:

- a Kubernetes `Deployment` for the selected component;
- a `ClusterIP` `Service`;
- `/healthz` liveness and `/readyz` readiness probes;
- an optional Gateway API `HTTPRoute`;
- an optional `PodDisruptionBudget`;
- an optional per-service Liquibase migration `Job` executed as an Argo CD `PreSync` hook.

PostgreSQL and Kafka are external dependencies. Their host, port/brokers and
non-secret connection settings are declared by the service that uses them. Login,
password and other credentials are stored in OpenBao and synchronized by an
`ExternalSecret` rendered by this chart. The existing `SecretStore` is not created
or changed by this chart.

## Kafka single-broker

The repository contains the minimal Kafka configuration in
`values/kafka-minimal-values.yaml`. It uses the `kafka` Helm chart from
`https://repo.helmforge.dev`, Kafka KRaft `single-broker` mode, one internal
`ClusterIP` bootstrap Service named `kafka`, plaintext communication and an 8Gi
PVC. An Argo CD Sync Job creates the `analytics.events` topic with one partition
and replication factor one.

The service values configure the Kafka clients as follows:

| Service | Role | Topic | Consumer group |
| --- | --- | --- | --- |
| `link-service` | producer | `analytics.events` | — |
| `redirect-service` | producer | `analytics.events` | — |
| `metric-service` | consumer | `analytics.events` | `metric-service` |

`argocd/kafka-application.yaml` is a reference Application manifest. If Argo CD
does not allow applying Application manifests from the repository, create the
Application through the Argo CD UI:

1. Create an Application named `kafka` in project `default`.
2. Set the Helm source repository to `https://repo.helmforge.dev`, chart to
   `kafka`, and version to `2.0.0`.
3. Set the destination cluster to `https://kubernetes.default.svc` and namespace
   to `link-shorter`; enable namespace creation if the namespace is not present.
4. Configure the Helm values using `values/kafka-minimal-values.yaml`. With an
   Argo CD version that supports multiple sources, add the Git repository
   `https://github.com/CSU-2026-2/Link-shorter-helm.git` as a values source with
   ref `values`, then use
   `$values/values/kafka-minimal-values.yaml` as the values file. Otherwise,
   paste the contents of that file into the UI's Helm values field.
5. Sync the `kafka` Application and wait until the StatefulSet, Pod and topic
   creation Job complete successfully.
6. Sync or refresh the `link-service`, `redirect-service` and `metric-service`
   Applications. They connect to `kafka:9092` inside the same namespace.

The topic Job is part of the Kafka Helm values and is an Argo CD `Sync` hook. It
waits for the broker, then runs `kafka-topics.sh --create --if-not-exists` for
`analytics.events`.

## One Secret per service

Set `component.secretName` once in the service's values file. The chart creates one
`ExternalSecret` per service, targeting that Kubernetes Secret. The Deployment and
the migration Job use the same target Secret, and each container gets only the keys
it explicitly references through `secretKeyRef`.

Configure OpenBao with one KV entry per service. The existing `SecretStore/openbao`
is expected to point to the KV mount `secret`; therefore `remoteKey: link-service`
reads the full OpenBao path `secret/link-service`. The paths used by the chart are:

| OpenBao path | Target Kubernetes Secret in `link-shorter` | Keys used by the current values |
| --- | --- | --- |
| `secret/link-service` | `link-service` | `POSTGRES_USER`, `POSTGRES_PASSWORD` |
| `secret/redirect-service` | `redirect-service` | `POSTGRES_USER`, `POSTGRES_PASSWORD` |
| `secret/metric-service` | `metric-service` | `POSTGRES_USER`, `POSTGRES_PASSWORD` |

`redirect-service` uses PostgreSQL for its redirect outbox and Kafka for
`analytics.events`. It resolves short codes through the internal gRPC endpoint
of `link-service`. The Link release exposes `component.grpc.port` (9090 by
default) on its container and ClusterIP Service and sets `GRPC_ADDRESS` to listen
on that port. The Redirect release sets `LINK_GRPC_ADDRESS` to
`link-service:9090`; this short DNS name assumes both releases are in the same
namespace and the Link Service is named `link-service`. Update the address if
the Service name, namespace or port changes (for example,
`link-service.link-shorter.svc:9090` across namespaces). The gRPC connection is
plaintext inside the cluster and is not exposed through the HTTPRoute.

Use `UPPER_SNAKE_CASE` for the keys. Each `credentials.keys` entry maps a
container environment variable (left) to a key in the same service Secret
(right). Liquibase receives `LIQUIBASE_COMMAND_USERNAME` and
`LIQUIBASE_COMMAND_PASSWORD`, both mapped to the same `POSTGRES_USER` and
`POSTGRES_PASSWORD` keys used by the application. If migrations need a separate
database account, add separate Vault keys and map those keys instead.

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

Only a service that declares `component.migrations.enabled: true` gets a migration
Job. Its database host, port and name are declared under
`component.migrations.database`, independently from the application dependency.
Migration credentials are read from the same target Kubernetes Secret. The
`ExternalSecret` is applied as an Argo CD `PreSync` hook at wave `-2`, and the
migration Job runs as a `PreSync` hook at wave `-1`.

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

Before installation, make sure the existing `SecretStore/openbao` is available in
the release namespace and that the OpenBao paths contain the required keys. The
chart then creates the `ExternalSecret` and the target Kubernetes Secret. To check
the synchronization status and key names without printing values:

```bash
kubectl -n link-shorter get externalsecret link-service
kubectl -n link-shorter describe externalsecret link-service
kubectl -n link-shorter describe secret link-service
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
