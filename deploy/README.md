# Deploying BookDNA to a local Kubernetes cluster

## Tools

| Tool | What it is | Install (Linux x86_64) |
|---|---|---|
| Docker | Builds images; kind runs its nodes as Docker containers | preinstalled in Codespaces |
| kind | "Kubernetes in Docker": a real cluster on your machine | see below |
| kubectl | The command-line client for any Kubernetes cluster | `kubectl version --client` to check |
| helm | Package manager / templating for Kubernetes manifests | `helm version` to check (v4 here) |

```bash
# kind: one static binary. Pin a stable release; /dl/latest can be a pre-release.
mkdir -p ~/.local/bin
curl -sSLo ~/.local/bin/kind https://kind.sigs.k8s.io/dl/v0.33.0/kind-linux-amd64
chmod +x ~/.local/bin/kind
kind version
```

## 1. Build the images

```bash
docker build -t bookdna-backend:0.1  backend
docker build -t bookdna-frontend:0.1 frontend
```

## 2. Create the cluster and load the images

```bash
kind create cluster --config deploy/kind-config.yaml   # also switches kubectl to context kind-bookdna
kubectl get nodes                                      # wait for STATUS Ready
kind load docker-image bookdna-backend:0.1 bookdna-frontend:0.1 --name bookdna
```

The cluster's node has its own container runtime (containerd) and can't see
images in your local Docker. `kind load` copies them in, so no registry is needed.
Re-run it after every rebuild, with a **new tag**.

To delete everything: `kind delete cluster --name bookdna`.

## 3. Create the Secret and install the chart

```bash
deploy/create-secret.sh backend/.env       # prints only the key names
helm install bookdna deploy/bookdna --wait  # --wait: return once pods are Ready
kubectl get pods,svc,pvc                    # 2 pods Running, PVC Bound
```

## 4. Open the app

```bash
kubectl port-forward svc/bookdna-frontend 8080:80   # keep this running
```

Then visit http://localhost:8080. In a Codespace, open the forwarded port 8080
from the Ports tab. The port-forward stops when you close that terminal, and it
breaks if the frontend pod it is attached to is replaced. Just run it again.

Useful checks:

```bash
curl localhost:8080/api/health                       # through nginx to the backend
kubectl exec deploy/bookdna-backend -- ls -l /data   # the SQLite file on the volume
kubectl logs deploy/bookdna-backend -f               # timing lines per search
```

## 5. Upgrade, break, diagnose, roll back

```bash
# Upgrade: new image tag and/or config value
docker build -t bookdna-backend:0.2 backend
kind load docker-image bookdna-backend:0.2 --name bookdna
helm upgrade bookdna deploy/bookdna --set backend.image.tag=0.2 --rollback-on-failure --timeout 2m
helm history bookdna

# Diagnose a pod that won't start
kubectl get pods                                   # STATUS column: CreateContainerConfigError, CrashLoopBackOff, ...
kubectl describe pod <pod>                         # read the Events at the bottom first
kubectl logs <pod>                                 # app output (empty if the container never started)
kubectl logs <pod> --previous                      # output of the last crashed run
kubectl get events --sort-by=.lastTimestamp --field-selector type=Warning
helm get values bookdna --revision <n>             # what was overridden in that revision

# Roll back to a known-good revision
helm rollback bookdna <revision> --wait
```

`--rollback-on-failure` is Helm v4's name for v3's `--atomic`: if the pods
aren't Ready within `--timeout`, Helm rolls back by itself. The chart also
refuses to install or upgrade if the API-key Secret is missing (see the
`bookdna.checkSecret` helper and [docs/k8s-rca.md](../docs/k8s-rca.md)).

Readiness-probe "connection refused" warnings in the first seconds after a pod
starts are normal: uvicorn isn't listening yet. Worry only if they continue.
