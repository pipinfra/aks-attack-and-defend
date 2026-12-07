# Evidence: Pod Security Standards block it

Same cluster, a new namespace `myapp` with Pod Security Standards (`restricted`) enforced:

```
$ kubectl apply -f namespace-pss-restricted.yaml
namespace/myapp created
```

## The privileged pod is rejected

```
$ kubectl apply -f evil-pod-privileged.yaml
Error from server (Forbidden): error when creating "evil-pod-privileged.yaml": pods "evil-pod" is forbidden:
violates PodSecurity "restricted:latest":
  privileged (container "evil" must not set securityContext.privileged=true),
  allowPrivilegeEscalation != false (container "evil" must set securityContext.allowPrivilegeEscalation=false),
  unrestricted capabilities (container "evil" must set securityContext.capabilities.drop=["ALL"]),
  runAsNonRoot != true (pod or container "evil" must set securityContext.runAsNonRoot=true),
  seccompProfile (pod or container "evil" must set securityContext.seccompProfile.type to "RuntimeDefault" or "Localhost")
```

## The exact pod that got root on the node (`evil-pod-hostpath.yaml`) is rejected too

```
$ sed 's/namespace: attack-lab/namespace: myapp/' evil-pod-hostpath.yaml | kubectl apply -f -
Error from server (Forbidden): error when creating "STDIN": pods "evil-pod-hostpath" is forbidden:
violates PodSecurity "restricted:latest":
  host namespaces (hostPID=true),
  privileged (container "evil" must not set securityContext.privileged=true),
  allowPrivilegeEscalation != false (container "evil" must set securityContext.allowPrivilegeEscalation=false),
  unrestricted capabilities (container "evil" must set securityContext.capabilities.drop=["ALL"]),
  restricted volume types (volume "host-root" uses restricted volume type "hostPath"),
  runAsNonRoot != true (pod or container "evil" must set securityContext.runAsNonRoot=true),
  seccompProfile (pod or container "evil" must set securityContext.seccompProfile.type to "RuntimeDefault" or "Localhost")
```

Neither pod is created. Admission rejects both before the scheduler ever sees them — there is no container to exec into, no `hostPath`, no root shell.

## Why this blocks the attack in [`01-attack.md`](01-attack.md)

| Control the attack relied on | PSS `restricted` requirement that blocks it |
|---|---|
| `securityContext.privileged: true` | `privileged` must not be set |
| `hostPath` volume mounting `/` | `hostPath` is a restricted volume type |
| `hostPID: true` | host namespaces are rejected |

Pod Security admission checks this at the API server, before the pod is ever scheduled — it is not a runtime detection, it is a hard block.
