# Kubernetes Security on AKS: Attack and Defend

A home-lab project: build an AKS cluster, break out of a container on purpose, then block the same attack with admission controls and show the block works.

> **Scope:** personal lab on my own Azure subscription. Nothing here comes from an employer environment.

## The idea

Most Kubernetes security advice is "turn on Pod Security Standards". This lab shows *why*:

1. **Attack:** a privileged pod with the node's root filesystem mounted gives a root shell on the node, the kubelet credentials and every other pod's service account token.
2. **Defend:** a namespace with Pod Security Standards (`restricted`) rejects the same pod at admission.
3. **Prove it:** re-run the attack against the hardened namespace and watch it fail.

## Layout

| Path | What it is |
|---|---|
| `terraform/` | AKS cluster: Entra ID auth with local accounts disabled, Cilium dataplane, Istio, Azure Policy (Gatekeeper), Workload Identity, Prometheus and Grafana |
| `manifests/01-attack/` | The attack pods: privileged only, and privileged + `hostPath: /` |
| `manifests/02-defend/` | Namespace with Pod Security Standards `restricted` enforced |
| `manifests/03-workload-identity/` | Service account and test pod that authenticate to Azure with no stored secret |
| `manifests/04-kyverno/` | Kyverno validate, mutate and generate policies |

## Attack

```bash
kubectl create namespace attack-lab        # no Pod Security labels
kubectl apply -f manifests/01-attack/evil-pod-hostpath.yaml
kubectl exec -it -n attack-lab evil-pod-hostpath -- chroot /host /bin/bash
```

From inside the pod, the host filesystem is at `/host`. With `nsenter` you can also join the node's namespaces:

```bash
nsenter -t 1 -m -u -i -n -p -- /bin/bash   # works because the pod sets hostPID: true and is privileged
```

What this exposes: the node filesystem, kubelet credentials and the service account tokens of other pods on that node.

## Defend

```bash
kubectl apply -f manifests/02-defend/namespace-pss-restricted.yaml   # namespace "myapp", enforce: restricted
kubectl apply -f manifests/01-attack/evil-pod-privileged.yaml        # targets namespace "myapp"
```

Pod Security admission rejects the pod. `restricted` blocks privileged containers, `hostPath` volumes, running as root and privilege escalation.

## Extra guardrails

- **Kyverno** (`manifests/04-kyverno/`): reject unpinned or `:latest` images, default `allowPrivilegeEscalation: false`, and auto-generate a default-deny `NetworkPolicy` for labelled namespaces. Install Kyverno with Helm first (`helm repo add kyverno https://kyverno.github.io/kyverno/ && helm install kyverno kyverno/kyverno -n kyverno --create-namespace`), then `kubectl create namespace kyverno-lab` because the policies are scoped to it.
- **Azure Policy for Kubernetes** (Gatekeeper) is enabled in `terraform/main.tf` with `azure_policy_enabled = true`.
- **Workload Identity** (`manifests/03-workload-identity/`): the pod gets an Azure token through the cluster's OIDC issuer. No client secret is stored anywhere.

## Run it yourself

```bash
cd terraform
cp backend.tf.example backend.tf            # fill in your state storage, or delete it to use local state
echo 'admin_group_object_id = "<your-entra-group-object-id>"' > terraform.tfvars
terraform init && terraform apply
az aks get-credentials --name cluster-k8s --resource-group rg-k8s
```

Clean up afterwards. The cluster costs money: `terraform destroy`.

## Evidence

Captured outputs go in `docs/evidence/`. The exact commands are in [`docs/capture-evidence.md`](docs/capture-evidence.md).

- [`docs/evidence/01-attack.md`](docs/evidence/01-attack.md) — the attack: node filesystem and kubelet credentials readable from inside the container, root shell on the node via `nsenter`. **Done.**
- [`docs/evidence/02-defend.md`](docs/evidence/02-defend.md) — Pod Security Standards (`restricted`) rejecting the same pods at admission. **Done.**

<!-- TODO: add terminal output or screenshots from a fresh run:
     1. root shell on the node from the hostPath pod
     2. the admission error when applying the same pod to the PSS namespace
     This is what turns the README from a claim into proof. -->

## Notes

- `evil-pod-privileged.yaml` is privileged only, so it shows the PSS rejection. `evil-pod-hostpath.yaml` is the full escape.
- The `admin_group_object_id` has no default on purpose. Keep `terraform.tfvars` out of git (see `.gitignore`).
