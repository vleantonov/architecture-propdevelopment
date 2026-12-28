#!/usr/bin/env bash
set -euo pipefail

profile=propdevelopment-task4
export KUBECONFIG="${KUBECONFIG:-$HOME/.kube/$profile/config}"
admin() { kubectl --context="$profile" "$@"; }
admin get node "$profile" -o name

for domain in sales housing finance data; do
    admin create namespace "pd-$domain" --dry-run=client -o yaml | admin apply -f -
done

# Первые две роли переиспользуются в доменах через RoleBinding.
admin apply -f - <<'YAML'
apiVersion: rbac.authorization.k8s.io/v1
kind: ClusterRole
metadata:
  name: pd-viewer
rules:
  - apiGroups: [""]
    resources: ["pods", "services", "resourcequotas", "limitranges"]
    verbs: ["get", "list", "watch"]
  - apiGroups: ["apps"]
    resources: ["deployments", "statefulsets", "daemonsets", "replicasets"]
    verbs: ["get", "list", "watch"]
  - apiGroups: ["batch"]
    resources: ["jobs", "cronjobs"]
    verbs: ["get", "list", "watch"]
  - apiGroups: ["networking.k8s.io"]
    resources: ["ingresses", "networkpolicies"]
    verbs: ["get", "list", "watch"]
---
apiVersion: rbac.authorization.k8s.io/v1
kind: ClusterRole
metadata:
  name: pd-operator
rules:
  - apiGroups: ["apps"]
    resources: ["deployments/scale", "statefulsets/scale"]
    verbs: ["get", "update", "patch"]
  - apiGroups: [""]
    resources: ["resourcequotas", "limitranges"]
    verbs: ["create", "update", "patch"]
---
apiVersion: rbac.authorization.k8s.io/v1
kind: ClusterRole
metadata:
  name: pd-platform
rules:
  - apiGroups: [""]
    resources: ["nodes", "namespaces"]
    verbs: ["get", "list", "watch"]
  - apiGroups: [""]
    resources: ["namespaces"]
    verbs: ["create"]
---
apiVersion: rbac.authorization.k8s.io/v1
kind: Role
metadata:
  name: pd-smart-home-secret-reader
  namespace: pd-housing
rules:
  - apiGroups: [""]
    resources: ["secrets"]
    resourceNames: ["smart-home-partner"]
    verbs: ["get"]
YAML
