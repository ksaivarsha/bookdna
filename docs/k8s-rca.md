# RCA: backend outage after a Helm upgrade with a misspelled Secret name

**Date:** 2026-12-07 · **Environment:** local kind cluster `bookdna`, Helm release `bookdna` · **Impact:** about 80 s of API outage (every `/api` call returned 502; the page shell still loaded) · **Status:** resolved, safeguard added

This was a deliberate failure, triggered to practise debugging. It's written up as if it were real.

## What happened

| Time | Event |
|---|---|
| 22:47:30 | Revision 2 deployed (backend 0.2). Healthy. |
| 22:48:01 | `helm upgrade bookdna deploy/bookdna --set secret.name=bookdna-secret --wait --timeout 60s` (revision 3). The real Secret is `bookdna-secrets`. |
| 22:48:01 | The backend uses `strategy: Recreate`, so Kubernetes **stopped the healthy pod first**, then created the new one. |
| 22:48:02 | The new pod is stuck in `CreateContainerConfigError`: the kubelet can't build its environment because the Secret it references doesn't exist. The backend Service has no ready endpoints, so nginx returns **502** for every `/api` request. |
| 22:49:01 | Helm gives up: `UPGRADE FAILED: … Available: 0/1, context deadline exceeded`. Revision 3 is marked `failed`, **but the broken pod stays in place.** A failed upgrade is not undone automatically. |
| 22:49:19 | `helm rollback bookdna 2 --wait` (revision 4). The pod is Ready about 10 s later. Search works again (4 of 4 shelves). |

**Root cause:** the Deployment's `secretKeyRef` pointed at a Secret name that didn't exist. `ANTHROPIC_API_KEY` is a required reference (`optional: false`), so the container could not be created.

**Contributing factors:**
1. The chart deliberately keeps the Secret out of Helm, so Helm had no idea whether the Secret existed and rendered the bad name without complaint.
2. `strategy: Recreate` (needed because SQLite allows one writer) turns any failed backend rollout into a full outage, not a stalled rollout with the old pod still serving.
3. The upgrade ran without `--rollback-on-failure`, so the broken state persisted after Helm's timeout until someone rolled back by hand.

## How we found it

1. **`kubectl get pods`**: status `CreateContainerConfigError`. This already means "Kubernetes couldn't assemble the container's config (env, volumes)", not "the app crashed".
2. **`kubectl logs <pod>`**: `container "backend" … is waiting to start`. No application logs at all, which confirmed the app never ran, so the problem wasn't in the Python code.
3. **`kubectl describe pod <pod>`**: the **Events** section at the bottom showed `Error: secret "bookdna-secret" not found` (repeated 7 times). The `Environment` section showed `ANTHROPIC_API_KEY: <set to the key 'ANTHROPIC_API_KEY' in secret 'bookdna-secret'> Optional: false`.
4. **`kubectl get secrets`**: only `bookdna-secrets` exists. A one-letter typo.
5. **`helm get values bookdna --revision 3`**: showed the override `secret.name: bookdna-secret`, tying the failure to that exact upgrade.
6. For the 502: `kubectl get endpointslices -l kubernetes.io/service-name=bookdna-backend` listed the pod's IP but with **`ready=false`**, so the Service had nowhere to send traffic.

Red herring: `kubectl get events` also showed several older `Readiness probe failed: connection refused` warnings. Those come from every pod's first few seconds, before uvicorn is listening, and are normal.

## Fix

- **Immediate:** `helm rollback bookdna 2 --wait`, which restored the previous pod template, including the correct Secret name.
- **Permanent:** the chart now checks for the Secret before it changes anything. The `bookdna.checkSecret` helper in `deploy/bookdna/templates/_helpers.tpl` uses Helm's `lookup` to confirm that the Secret and its `ANTHROPIC_API_KEY` key exist, and calls `fail` otherwise. Re-running the same bad upgrade now stops with:

  ```
  Error: UPGRADE FAILED: execution error at (bookdna/templates/backend-deployment.yaml:4:4):
  Secret "bookdna-secret" not found in namespace "default". Create it first:
  deploy/create-secret.sh backend/.env  (or fix secret.name)
  ```

  No revision is created and the running pod is untouched. The check skips itself when there's no cluster (`helm template`, client-side dry runs).

## Prevention

- **Always upgrade with `--rollback-on-failure --timeout 2m`** (Helm v4's name for v3's `--atomic`). A failed rollout then rolls itself back.
- **Keep the pre-flight Secret check** in the chart. Do the same for anything else the chart references but doesn't own.
- **Preview before applying:** `helm template` with the new values (or the `helm-diff` plugin) shows exactly which lines change.
- **Change values in `values.yaml` and commit, rather than one-off `--set`.** The change gets reviewed, and the next plain `helm upgrade` doesn't silently drop it.
- **Accept that `Recreate` means downtime** on every backend change, and that a bad change means an outage. The real fix for zero-downtime deploys is moving the database to a server (e.g. Postgres) so the backend can run several replicas with a rolling update.

## Confusing things during setup

1. **`kind`'s "latest" download was an alpha.** `https://kind.sigs.k8s.io/dl/latest/` served `v0.34.0-alpha`. Pin a release from the GitHub releases page (v0.33.0 here).
2. **kind can't see local Docker images.** The node runs its own containerd. Every new image needs `kind load docker-image`, and a **new tag**: reusing a tag can leave the old image running.
3. **`VITE_*` variables are build-time.** Vite bakes them into the JavaScript, so changing the API base URL or PostHog token means rebuilding the frontend image, not restarting a pod.
4. **The frontend had `http://localhost:8000` hardcoded.** Inside the cluster the browser must call its own origin (`/api`), which nginx forwards. Fixed with `VITE_API_BASE_URL`.
5. **nginx buffering hides streaming.** Without `proxy_buffering off`, all four shelves would have appeared together at the end.
6. **nginx and DNS.** A fixed `resolver` address works in Docker (`127.0.0.11`) but not in Kubernetes. The official image's `NGINX_ENTRYPOINT_LOCAL_RESOLVERS=1` plus a `.template` config solves both. Also, nginx's `resolver` directive ignores DNS search domains, so short names like `bookdna-backend` only work in a plain `proxy_pass` (resolved once at startup), not through a variable.
7. **SQLite constrains the deployment.** One replica, `Recreate` strategy, and `fsGroup` so the non-root user can write to the volume.
8. **A ConfigMap change doesn't restart pods.** The `checksum/config` annotation is the usual workaround.
9. **The PVC sat at `Pending`** until the backend pod was scheduled. That's `WaitForFirstConsumer`, not an error.
10. **Passing secrets without leaking them.** `--set key=...` would store the key in Helm's release record and shell history. A Secret created outside Helm avoids that. Also, a Kubernetes Secret is base64-encoded, not encrypted.
11. **Process substitution in a bash array.** `args=(--from-file=K=<(printf ...))` fails with `error reading /dev/fd/63`, because the pipe closes when that line finishes. A private `mktemp -d` folder works instead.
12. **Helm v4 renamed things.** `--atomic` is now `--rollback-on-failure`, and `--wait` takes a strategy (`watcher`, `hookOnly`, `legacy`).
13. **`helm upgrade` failing doesn't undo anything,** and `helm rollback` doesn't delete the bad revision. It adds a new one.
14. **`kubectl port-forward` attaches to one pod.** If that pod is replaced, the forward breaks and has to be restarted. It's a development tool, not how you expose an app.
15. **"Connection refused" readiness warnings right after a pod starts** are normal noise.
