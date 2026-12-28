#!/usr/bin/env bash
# Учебный Minikube. Администратор подписывает только созданные здесь запросы.
set -euo pipefail
umask 077

profile=propdevelopment-task4
base="$HOME/.kube/$profile"
export KUBECONFIG="${KUBECONFIG:-$base/config}"
admin() { kubectl --context="$profile" "$@"; }
admin get node "$profile" -o name

mkdir -p "$base/users"
work=$(mktemp -d "$base/users/.issue.XXXXXXXX")
trap 'rm -rf -- "$work"' EXIT

# В пользовательские конфигурации попадают только адрес API и открытый сертификат CA.
server=$(admin config view --minify -o jsonpath='{.clusters[0].cluster.server}')
ca=$(admin config view --minify --flatten --raw -o jsonpath='{.clusters[0].cluster.certificate-authority-data}')
[[ "$server" == https://* && -n "$ca" ]]

issue_user() {
    local user=$1 group=$2 namespace=$3
    local config="$base/users/$user.yaml" request name certificate identity

    # Повторный запуск сохраняет действующий сертификат того же кластера.
    if [[ -s "$config" ]] &&
       [[ $(kubectl --kubeconfig="$config" config view -o jsonpath='{.clusters[0].cluster.server}') == "$server" ]] &&
       [[ $(kubectl --kubeconfig="$config" config view --raw -o jsonpath='{.clusters[0].cluster.certificate-authority-data}') == "$ca" ]]; then
        identity=$(kubectl --kubeconfig="$config" auth whoami -o jsonpath='{.status.userInfo.username}{" "}{.status.userInfo.groups[*]}' 2>/dev/null || true)
        if [[ "$identity " == "$user "* && " $identity " == *" $group "* ]]; then
            echo "$user ($group) — сертификат действует"
            return
        fi
    fi

    # Kubernetes использует CN как имя пользователя, O как группу RBAC.
    openssl req -new -newkey rsa:2048 -nodes -subj "/CN=$user/O=$group" \
        -keyout "$work/key.pem" -out "$work/request.pem" 2>"$work/openssl.log" ||
        { cat "$work/openssl.log" >&2; return 1; }
    request=$(openssl base64 -A -in "$work/request.pem")
    name=$(admin create -f - -o jsonpath='{.metadata.name}' <<EOF
apiVersion: certificates.k8s.io/v1
kind: CertificateSigningRequest
metadata:
  generateName: $user-
spec:
  request: $request
  signerName: kubernetes.io/kube-apiserver-client
  expirationSeconds: 86400
  usages: ["client auth"]
EOF
    )
    admin certificate approve "$name"
    admin wait --for=jsonpath='{.status.certificate}' "csr/$name" --timeout=45s
    certificate=$(admin get csr "$name" -o jsonpath='{.status.certificate}')
    [[ -n "$certificate" ]]

    cat > "$work/config" <<EOF
apiVersion: v1
kind: Config
clusters:
- name: $profile
  cluster:
    server: $server
    certificate-authority-data: $ca
users:
- name: $user
  user:
    client-certificate-data: $certificate
    client-key-data: $(openssl base64 -A -in "$work/key.pem")
contexts:
- name: $user
  context:
    cluster: $profile
    namespace: $namespace
    user: $user
current-context: $user
EOF
    kubectl --kubeconfig="$work/config" auth whoami
    mv "$work/config" "$config"
    admin delete csr "$name"
}

for domain in sales housing finance data; do
    issue_user "pd-$domain-viewer" "pd-$domain-viewers" "pd-$domain"
    issue_user "pd-$domain-operator" "pd-$domain-operators" "pd-$domain"
done
issue_user pd-platform-engineer pd-platform-ops default
issue_user pd-security pd-housing-security pd-housing
