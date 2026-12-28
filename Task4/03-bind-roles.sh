#!/usr/bin/env bash
set -euo pipefail

profile=propdevelopment-task4
base="$HOME/.kube/$profile"
export KUBECONFIG="${KUBECONFIG:-$base/config}"
admin() { kubectl --context="$profile" "$@"; }
admin get node "$profile" -o name

# Группы указаны в поле O сертификатов из 01-create-users.sh.
for domain in sales housing finance data; do
    ns="pd-$domain"
    admin -n "$ns" create rolebinding pd-read --clusterrole=pd-viewer \
        --group="$ns-viewers" --group="$ns-operators" \
        --dry-run=client -o yaml | admin apply -f -
    admin -n "$ns" create rolebinding pd-configure --clusterrole=pd-operator \
        --group="$ns-operators" --dry-run=client -o yaml | admin apply -f -
done

admin create clusterrolebinding pd-platform --clusterrole=pd-platform \
    --group=pd-platform-ops --dry-run=client -o yaml | admin apply -f -
admin -n pd-housing create rolebinding pd-smart-home-secret-reader \
    --role=pd-smart-home-secret-reader --group=pd-housing-security \
    --dry-run=client -o yaml | admin apply -f -

# Используем настоящие клиентские сертификаты. Ошибка соединения не считается отказом RBAC.
checks=0
check() {
    local expected=$1 user=$2 result code=0
    shift 2
    result=$(kubectl --kubeconfig="$base/users/$user.yaml" auth can-i "$@") || code=$?
    if [[ "$result" != "$expected" || ( "$result:$code" != yes:0 && "$result:$code" != no:1 ) ]]; then
        echo "Ошибка: $user, $*, ожидалось $expected, получено '$result' (код $code)" >&2
        exit 1
    fi
    checks=$((checks + 1))
}

for domain in sales housing finance data; do
    ns="pd-$domain"
    viewer="$ns-viewer"
    operator="$ns-operator"
    check yes "$viewer" list pods -n "$ns"
    check no  "$viewer" patch deployments.apps --subresource=scale -n "$ns"
    check yes "$operator" get deployments.apps -n "$ns"
    check yes "$operator" patch deployments.apps --subresource=scale -n "$ns"
    check yes "$operator" create resourcequotas -n "$ns"
    check no  "$operator" patch deployments.apps -n "$ns"
    check no  "$operator" create pods -n "$ns"
    check no  "$operator" create pods --subresource=exec -n "$ns"
    check no  "$operator" create rolebindings.rbac.authorization.k8s.io -n "$ns"
    for user in "$viewer" "$operator"; do
        check no "$user" list secrets -n "$ns"
        check no "$user" get secrets/smart-home-partner -n pd-housing
        check no "$user" list pods -n kube-system
    done
    for other in pd-sales pd-housing pd-finance pd-data; do
        if [[ "$other" != "$ns" ]]; then
            check no "$viewer" list pods -n "$other"
            check no "$operator" patch deployments.apps --subresource=scale -n "$other"
        fi
    done
done

check yes pd-platform-engineer create namespaces
check yes pd-platform-engineer list nodes
check no  pd-platform-engineer delete namespaces
check no  pd-platform-engineer get secrets/smart-home-partner -n pd-housing
check no  pd-platform-engineer create clusterrolebindings.rbac.authorization.k8s.io
check yes pd-security get secrets/smart-home-partner -n pd-housing
check no  pd-security get secrets/other -n pd-housing
check no  pd-security get secrets/smart-home-partner -n pd-finance
check no  pd-security list secrets -n pd-housing
check no  pd-security watch secrets -n pd-housing
check no  pd-security update secrets/smart-home-partner -n pd-housing
echo "Проверки RBAC пройдены: $checks"
