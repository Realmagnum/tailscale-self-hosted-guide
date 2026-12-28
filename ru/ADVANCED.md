# Продвинутый трек Headscale и Tailscale: DevOps, кластеры, наблюдаемость и масштаб

🌐 [English version](../ADVANCED.md) · **Русский**

Трек 3 руководства: DevOps-автоматизация, интеграция с Kubernetes и `tsnet`, наблюдаемость, границы комплаенса и масштабирование на 250–1000+ узлов. Предполагается, что базовый контур у вас уже работает по [Headscale.md](Headscale.md).

---

## 1. Автоматизация и Policy-as-Code

### 1.1 GitOps для `acl.hujson` и секция `tests`

Ручная правка `acl.hujson` на хабе не масштабируется на команду. Храните `acl.hujson` в Git, проводите ревью через PR, проверяйте политику в CI и применяйте после слияния (`SIGHUP`).

Headscale `0.29.9` поддерживает блок `"tests"` в HuJSON (`cmd/headscale/cli/policy.go`). Команда `headscale policy check -f /etc/headscale/acl.hujson` прогоняет `"tests"` по пользователям и узлам (или напрямую по БД при остановленном сервере с `--bypass-grpc-and-access-database-directly`):

```jsonc
{
  "tagOwners": {"tag:srv": ["infra@"]},
  "groups": {"group:users": ["anna@"]},
  "grants": [
    {"src": ["group:users"], "dst": ["tag:srv"], "ip": ["tcp:443"]}
  ],
  "tests": [
    {"src": "anna@", "accept": ["tag:srv:443"], "deny": ["tag:srv:22"]}
  ]
}
```

Готовый шаблон политики и CI-проверки: [examples/gitops-acl/](../examples/gitops-acl/).

### 1.2 Zero-Touch Provisioning (`cloud-init`, `Ansible`, `Terraform`)

- **`cloud-init`:** установка `tailscale` из `pkgs.tailscale.com` (`stable`) и автоматический вход по короткоживущему тегированному `preauthkey` (`hs preauthkeys create --tags tag:srv --expiration 1h`).
- **`Ansible`:** используйте MagicDNS (`wiki-01.ts.example.com`) как `ansible_host`, чтобы управлять серверами за CGNAT/NAT без публичного SSH.
- **`Terraform`:** декларативное управление `users`, `preauthkeys` и одобрением маршрутов через community-провайдер `headscale`.

Готовые шаблоны `cloud-init` и `Ansible`: [examples/provisioning/](../examples/provisioning/).

---

## 2. Интеграция с кластерами и приложениями

### 2.1 Kubernetes + Headscale `0.29.x` (без Tailscale SaaS Operator)

Официальный Tailscale Kubernetes Operator опирается на OAuth-клиенты Tailscale Cloud API (совместимость с Headscale начинается в `0.30.x` `/api/v2`). На `0.29.x` используйте официальный образ `tailscale/tailscale:stable` (`containerboot`) с `TS_AUTHKEY`, `TS_KUBE_SECRET`, `TS_ROUTES` и `TS_EXTRA_ARGS="--login-server=https://hs.example.com"`:

1. **Паттерн sidecar:** контейнер `tailscale` рядом с приложением в поде; `TS_KUBE_SECRET` (нужны RBAC-права `get/create/update/patch` на `Secrets`) сохраняет идентичность узла при рестартах.
2. **In-cluster `subnet-router`:** отдельный под с `TS_ROUTES` анонсирует Pod/Service CIDR и приватный `kube-apiserver`, чтобы `kubectl` работал без публикации `:6443` в интернет.

Готовый манифест `Deployment` + RBAC: [examples/k8s-sidecar/](../examples/k8s-sidecar/).

### 2.2 Встроенный стек Tailscale в Go-сервисах (`tsnet`)

Для Go-микросервисов, внутренних утилит и AI-агентов библиотека `tailscale.com/tsnet` поднимает узел tailnet прямо внутри процесса — без системного `tailscaled`, без root и с отдельными `grants`:

```go
srv := &tsnet.Server{
    Hostname:   "internal-api",
    ControlURL: "https://hs.example.com",
    AuthKey:    os.Getenv("TS_AUTHKEY"),
    Dir:        "/var/lib/internal-api-tsnet",
}
defer srv.Close()

ln, err := srv.Listen("tcp", ":8080")
// Примечание: srv.ListenTLS требует встроенного ACME (Headscale 0.30.x+);
// на 0.29.x терминируйте TLS через внутренний прокси или ACME DNS-01.
```

### 2.3 Точечный egress без полного `0.0.0.0/0` (альтернатива App Connectors)

В Headscale нет доменных App Connectors. Когда нужен корпоративный белый IP только для партнёрских/банковских API без заворачивания видеозвонков через VPS:
1. **Точечные маршруты `/32` или `/24`:** анонсируйте с `subnet-router` VPS только IP-диапазоны нужных API вместо `0.0.0.0/0`.
2. **Внутренний HTTP/SOCKS5-прокси:** привяжите Squid/Tinyproxy/Caddy `forwardproxy` строго к `100.64.x.x:3128` на `tag:exit` и настройте PAC-правила в браузере/приложении только для целевых доменов.

---

## 3. Наблюдаемость, аудит и границы комплаенса

### 3.1 Метрики Prometheus и алерты (`0.29.9`)

Headscale отдаёт метрики на `metrics_listen_addr` (`:9090/metrics`). Ключевые метрики, проверенные в `headscale@v0.29.9` (`hscontrol/metrics.go`):

- `headscale_mapresponse_sent_total{status, type}` — рассылка `netmap` клиентам.
- `headscale_mapresponse_endpoint_updates_total{status}` — обновления эндпоинтов.
- `headscale_mapresponse_ended_total{reason}` — завершённые map-сессии.
- `http_requests_total` и `http_request_duration_seconds` — нагрузка на HTTP/DERP API.
- `process_cpu_seconds_total`, `go_goroutines`, `go_memstats_alloc_bytes` — нагрузка на процесс хаба.
- Опционально: `HEADSCALE_DEBUG_HIGH_CARDINALITY_METRICS=1` включает поузловую метрику `headscale_mapresponse_last_sent_seconds{type, id}` (осторожно на больших флотах).

Готовые правила алертов: [examples/observability/prometheus-alerts.yml](../examples/observability/prometheus-alerts.yml).

### 3.2 Аудит доступа и временный доступ (JIT)

В Headscale нет встроенных Network Flow Logs и `tsrecorder`. Компенсируйте централизованным сбором:
- логов OpenSSH (`sshd` пользователь + отпечаток ключа),
- access-логов обратного прокси (с реальными IP через `trusted_proxies`),
- логов соединений `nftables`/`iptables` на критичных серверах.

Для **JIT-доступа** используйте временное членство в `group:breakglass` или GitOps PR в `acl.hujson` с автоматическим откатом по таймеру.

### 3.3 Границы Headscale и компенсирующие меры (`0.29.9`)

- **Нет `Tailnet Lock`:** компрометация Headscale даёт контроль над `netmap` и ключами. Компенсируйте харденингом хаба, MFA на SSH/IdP и независимыми ключами OpenSSH `ed25519` / SSH CA.
- **Нет `postures`, `srcPosture` и `ipsets`** (`docs/ref/policy.md` в `v0.29.9`): проверяйте состояние устройств (шифрование диска, EDR) через Conditional Access на стороне IdP (Entra ID / Okta / Keycloak + MDM) и короткий `node.expiry` / `oidc.expiry`.

---

## 4. Сложные сети и масштаб (250–1000+ узлов)

### 4.1 Пересекающиеся подсети филиалов (`NETMAP` 1:1 NAT вместо `4via6`)

В Headscale нет полноценного `4via6` из Tailscale SaaS для одинаковых LAN `192.168.1.0/24` / `10.0.0.0/24`. Рабочие обходы:
1. **Stateless 1:1 `NETMAP` на `subnet-router` филиала:** отобразите конфликтующую `192.168.1.0/24` в уникальную виртуальную `/24` (`10.142.1.0/24`) и анонсируйте `10.142.1.0/24`:
   ```bash
   sudo iptables -t nat -A PREROUTING -d 10.142.1.0/24 -j NETMAP --to 192.168.1.0/24
   sudo iptables -t nat -A POSTROUTING -s 192.168.1.0/24 -j NETMAP --to 10.142.1.0/24
   ```
2. **Локальный бастион / reverse proxy** внутри конфликтной LAN для публикации конкретных HTTP/SSH-целей без маршрутизации подсети.

### 4.2 Отказоустойчивость control plane (SQLite + Litestream против PostgreSQL)

По `config-example.yaml` в `headscale@v0.29.9`, **PostgreSQL официально не рекомендуется** (оставлен для legacy; основной тестируемый бэкенд — SQLite WAL), а **active-active кластеризация не поддерживается** (состояние узлов и `netmap` живёт в памяти одного процесса).
- **Рекомендуемый HA:** **Active-Standby на SQLite + Litestream S3** (тёплый резерв перехватывает DNS/floating IP; действующие WireGuard-туннели переживают краткое переключение).
- **Legacy PostgreSQL (точные ключи `0.29.9`):** `host`, `port`, `name`, `user`, `pass`, `max_open_conns`, `max_idle_conns`, `conn_max_idle_time_secs`, `ssl` — строго в режиме **Active-Standby** (например, через `Keepalived`, чтобы в БД писал только один процесс).

### 4.3 Масштабирование на 500–1000+ узлов и шардирование

- **Не используйте `autogroup:self` на больших флотах:** в `docs/ref/policy.md` (`v0.29.9`) прямо указано, что `autogroup:self` компилирует правила на каждый узел и грузит CPU хаба — заменяйте на явные правила по пользователям/группам.
- **Следите за `process_cpu_seconds_total` и `headscale_mapresponse_sent_total`:** при росте динамичного флота выше ~250–500 узлов (или приближении к 1000) разносите независимые регионы/контуры по отдельным инстансам Headscale (`hs-eu.example.com`, `hs-us.example.com`) либо оценивайте кастомный патч `Indexed Peer Map` (см. [CASE_STUDIES.md](CASE_STUDIES.md)).
