| Роль  | Права роли | Группы пользователей |
| --- | --- | --- |
| `pd-viewer` (ClusterRole) | Только в своём домене — `get`, `list`, `watch` для Pods, Services, ResourceQuotas, LimitRanges, Deployments, StatefulSets, DaemonSets, ReplicaSets, Jobs, CronJobs, Ingresses и NetworkPolicies. Без журналов приложений и содержимого Secret. | Разработчики и аналитики функциональных команд — `pd-sales-viewers`, `pd-housing-viewers`, `pd-finance-viewers`, `pd-data-viewers`. Инженеры эксплуатации получают эту же роль в своём домене. |
| `pd-operator` (ClusterRole) | В дополнение к просмотру — `get`, `update`, `patch` для подресурса `scale` у Deployments и StatefulSets, а также `create`, `update`, `patch` для ResourceQuotas и LimitRanges своего домена. Без изменения шаблонов Pod. | Инженеры эксплуатации и DevOps продуктовых команд — `pd-sales-operators`, `pd-housing-operators`, `pd-finance-operators`, `pd-data-operators`. |
| `pd-platform` (ClusterRole) | На уровне кластера — `get`, `list`, `watch` для Nodes и Namespaces, `create` для Namespaces. Нет права удалять пространства имён, менять RBAC или читать данные приложений. | DevOps-инженеры, которым поручена настройка кластера, — `pd-platform-ops`. |
| `pd-smart-home-secret-reader` (Role) | Только `get` для одного Secret с именем `smart-home-partner` в пространстве `pd-housing`. Нельзя перечислять секреты, отслеживать их изменения или изменять значения. | Специалист по ИБ, отвечающий за интеграцию умного дома, — `pd-housing-security`. |

## Границы доступа

Продажи используют `pd-sales`, ЖКУ и умный дом — `pd-housing`, финансы — `pd-finance`, аналитика — `pd-data`. Для каждого домена созданы две тестовые учётные записи с суффиксами `-viewer` и `-operator`, например `pd-sales-viewer` и `pd-sales-operator`. Отдельные пользователи `pd-platform-engineer` и `pd-security` представляют платформенную группу и ИБ.

Две общие роли выдаются через [RoleBinding](https://kubernetes.io/docs/reference/access-authn-authz/rbac/#rolebinding-and-clusterrolebinding) в конкретном пространстве имён. Только `pd-platform` назначается через ClusterRoleBinding. Менеджеры, бухгалтеры, клиенты и внешние партнёры работают через бизнес-системы и не получают доступ к API Kubernetes.

Операторы могут менять число реплик, но не могут запускать произвольные Pod, подключаться к ним через `exec` или изменять привязки ролей. Это ограничивает [косвенный доступ к секретам через рабочие нагрузки](https://kubernetes.io/docs/concepts/security/rbac-good-practices/#workload-creation). Имя `smart-home-partner` выбрано для демонстрации доступа к реквизитам партнёра из задания 3. Секрет и тестовое приложение не создаются.

## Запуск в пустом Minikube

Нужны Bash, OpenSSL, kubectl, Minikube и запущенный Docker. Команды выполняются из каталога `Task4` с правами администратора отдельного учебного профиля.

```bash
export KUBECONFIG="$HOME/.kube/propdevelopment-task4/config"
mkdir -p "$(dirname "$KUBECONFIG")"
minikube start -p propdevelopment-task4 --driver=docker \
  --extra-config=apiserver.authorization-mode=Node,RBAC
./01-create-users.sh
./02-create-roles.sh
./03-bind-roles.sh
```

Первый скрипт выпускает [клиентские сертификаты через Kubernetes CSR](https://kubernetes.io/docs/tasks/tls/certificate-issue-client-csr/). Поле `CN` задаёт пользователя, `O` — его группу. Запрошенный срок действия — 24 часа. Для обновления истёкших сертификатов достаточно повторить первый скрипт. Персональные kubeconfig с закрытыми ключами сохраняются в `~/.kube/propdevelopment-task4/users` вне репозитория.

Второй скрипт создаёт пространства имён и роли. Третий привязывает группы к ролям и выполняет проверки `kubectl auth can-i` с персональными kubeconfig. При расхождении с ожидаемыми правами он завершается с ошибкой.

## Результат проверки

Проверено в Minikube 1.37.0 на Kubernetes 1.32.0 с kubectl 1.32.0. Все 95 проверок прав прошли и при первоначальном, и при повторном запуске. Через серверный `dry-run` подтверждено, что инженер ЖКУ может создать квоту в `pd-housing`, а читатель ЖКУ и инженер продаж получают отказ. Инженер платформы может создать пространство имён. Проверочные объекты не сохранялись.

## Примеры проверки

```bash
users="$HOME/.kube/propdevelopment-task4/users"
kubectl --kubeconfig="$users/pd-sales-viewer.yaml" auth can-i list pods -n pd-sales       # yes
kubectl --kubeconfig="$users/pd-sales-viewer.yaml" auth can-i list pods -n pd-finance     # no
kubectl --kubeconfig="$users/pd-housing-operator.yaml" auth can-i patch deployments.apps --subresource=scale -n pd-housing  # yes
kubectl --kubeconfig="$users/pd-platform-engineer.yaml" auth can-i create namespaces       # yes
kubectl --kubeconfig="$users/pd-security.yaml" auth can-i get secrets/smart-home-partner -n pd-housing  # yes
kubectl --kubeconfig="$users/pd-security.yaml" auth can-i list secrets -n pd-housing      # no
```
