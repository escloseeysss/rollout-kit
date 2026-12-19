![Rollout Kit](assets/cover.svg)

[![CI](https://github.com/escloseeysss/rollout-kit/actions/workflows/test.yml/badge.svg?branch=main)](https://github.com/escloseeysss/rollout-kit/actions/workflows/test.yml)

A Helm chart for stateless HTTP services. It flags disruption budgets that can block a node drain and leaves replica counts to the autoscaler when enabled.

## Try it locally

With Helm 3 or 4 installed, render the example manifests without a cluster.

```sh
helm template orders chart -f examples/production.yaml
helm template orders chart --set replicas=1
```

The second command fails with `pdb.minAvailable must be below the replica floor (1) to allow an eviction`. A single healthy pod cannot be evicted if the budget requires one to stay available. The [dev example](examples/dev.yaml) deliberately allows downtime by disabling the budget.

| Profile | Replicas | Minimum available | CPU request |
| --- | --- | --- | --- |
| [Dev](examples/dev.yaml) | 1 | No budget | 50m |
| [Defaults](chart/values.yaml) | 2 | 1 | 100m |
| [Production example](examples/production.yaml) | 3–12 via HPA | 2 | 250m |

## What to check before deploying

- The demo uses `hashicorp/http-echo`. Set `image.repository`, `image.tag`, `port` and both health paths for your service. An optional `image.digest` takes precedence over the tag. The container runs as UID 10001 with a read-only root filesystem.
- The ClusterIP Service exposes port 80. Startup and liveness share an endpoint. Keep dependency checks on the readiness path.
- Rolling updates use one surge pod and zero unavailable pods. Reserve capacity for the extra pod. The disruption budget covers voluntary evictions, while the Deployment controls updates.
- The CPU autoscaler needs a resource metrics API. When enabled, the Deployment omits `spec.replicas` and the budget check uses `autoscaling.minReplicas`.

## Verify

`make test` runs strict Helm lint and offline manifest tests with Ruby and Minitest. The tests check selectors, probes, security settings and rejected configurations. CI runs the same suite with Helm 3.19.0 and 4.1.1. These checks do not start a cluster or pull the demo image.
