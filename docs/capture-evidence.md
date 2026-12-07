# Capturing evidence

Run these in your own lab cluster and save the output to `docs/evidence/`. Before committing any file, remove tenant IDs, subscription IDs, emails and node names you don't want public.

## 1. Attack works (no Pod Security enforcement)

```bash
kubectl create namespace attack-lab
kubectl apply -f manifests/01-attack/evil-pod-hostpath.yaml
kubectl wait --for=condition=Ready pod/evil-pod-hostpath -n attack-lab --timeout=60s

# a) node filesystem visible
kubectl exec -n attack-lab evil-pod-hostpath -- ls /host/etc | head
# b) kubelet credentials
kubectl exec -n attack-lab evil-pod-hostpath -- ls /host/var/lib/kubelet
# c) root shell on the node
kubectl exec -n attack-lab evil-pod-hostpath -- nsenter -t 1 -m -u -i -n -p -- sh -c 'hostname; id'
```

Save as `docs/evidence/01-attack.txt` (or a screenshot).

## 2. Defense blocks it

```bash
kubectl apply -f manifests/02-defend/namespace-pss-restricted.yaml
kubectl apply -f manifests/01-attack/evil-pod-privileged.yaml
```

Expected: an admission error from `PodSecurity` naming the violated controls. Save as `docs/evidence/02-defend.txt`.

## 3. Same attack, hardened namespace

```bash
sed 's/namespace: attack-lab/namespace: myapp/' manifests/01-attack/evil-pod-hostpath.yaml | kubectl apply -f -
```

(The manifest names `attack-lab` in its metadata, so `-n myapp` alone would fail with a namespace mismatch. The `sed` retargets it.)

Expected: rejected for `privileged`, `hostPath`, `hostPID` and more. Save as `docs/evidence/03-same-attack-blocked.txt`.

## 4. Optional: Kyverno

```bash
kubectl create namespace kyverno-lab
kubectl apply -f manifests/04-kyverno/policies.yaml
kubectl run bad --image=nginx:latest -n kyverno-lab
```

Expected: rejected for `:latest`. Save as `docs/evidence/04-kyverno.txt`.

## 5. Clean up

```bash
terraform destroy
```
