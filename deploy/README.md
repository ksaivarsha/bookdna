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
