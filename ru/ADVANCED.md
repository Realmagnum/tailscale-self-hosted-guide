# Продвинутый трек Headscale и Tailscale: DevOps, кластеры, наблюдаемость и масштаб

🌐 [English version](../ADVANCED.md) · **Русский**

Трек 3 руководства: DevOps-автоматизация, спецтопологии (Edge VPS, site-to-site без SNAT, Kubernetes, `tsnet`), наблюдаемость и границы комплаенса, отказоустойчивость/мультитенантность/масштаб (250–1000+ узлов) и переход на `0.30.x`. Предполагается, что базовый контур у вас уже работает по [Headscale.md](Headscale.md).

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
- **`Ansible`:** развёртывание защищённого хаба Headscale `0.29.9` на любом Ubuntu/Debian VPS (`ansible-headscale-hub.yml`: Docker, Caddy на хосте, UFW, `fail2ban`, `journald`, `unattended-upgrades` и шифрованные `age`-бэкапы) и подключение клиентов с управлением по MagicDNS (`ansible-tailscale.yml`: `wiki-01.ts.example.com` как `ansible_host`) без публичного SSH.
- **`Terraform`:** декларативное управление `users`, `preauthkeys` и одобрением маршрутов через community-провайдер `headscale`.

Готовые шаблоны `cloud-init` и `Ansible`: [examples/provisioning/](../examples/provisioning/).

---

## 2. Специальные топологии и интеграции

### 2.1 Публикация выбранных сервисов в интернет (сценарий Edge VPS)

Если внутренние сервисы (`n8n`, `Nextcloud`, `Vaultwarden`, клиентские порталы) работают за CGNAT или офисным NAT, их можно избирательно вывести в интернет через небольшой публичный **Edge VPS** (`tag:edge`) — без проброса входящих портов на офисном роутере и без раскрытия его реального IP:

```text
Интернет (HTTPS :443) ──► Edge VPS (Caddy, tag:edge) ══ WireGuard tailnet ══► Backend (tag:srv, 100.64.0.2:5678)
                            │                                                     (за CGNAT/NAT,
                            └─ /admin/*, /webhook/* только с 100.64.0.0/10         входящие порты закрыты)
```

1. **Разделение или совмещение с хабом:** предпочтительно вынести `edge-proxy` на отдельный VPS. При совмещении на хабе (all-in-one) **всегда** подключайте VPS с `--accept-dns=false` (иначе возникнет DNS-петля) и не анонсируйте с него маршруты или `exit-node`. Запускайте Caddy на хосте или с `network_mode: host`, чтобы он напрямую видел `tailscale0` (`100.64.x.x`).
2. **Политика `grants` по принципу минимальных привилегий (`acl.hujson`):** разрешите `tag:edge` доступ **только** к конкретным портам публикуемых приложений на `tag:srv` (никогда `tcp:22` или `*`):
   ```jsonc
   {
     "tagOwners": {
       "tag:edge": ["infra@"],
       "tag:app-n8n": ["infra@"]
     },
     "grants": [
       {
         "src": ["tag:edge"],
         "dst": ["tag:app-n8n"],
         "ip": ["tcp:5678"]
       }
     ]
   }
   ```
3. **Конфиг Caddy с ограничением чувствительных путей (`/etc/caddy/Caddyfile`):**
   ```caddyfile
   app.example.com {
       header {
           Strict-Transport-Security "max-age=31536000; includeSubDomains"
           X-Content-Type-Options "nosniff"
           Referrer-Policy "strict-origin-when-cross-origin"
           -Server
       }

       @tailnetOnly {
           path_regexp tailnet (?i)^/(admin|webhook)(/|$)
           not remote_ip 100.64.0.0/10 fd7a:115c:a1e0::/48
       }
       respond @tailnetOnly 403

       reverse_proxy 100.64.0.2:5678
   }
   ```
4. **Правила эксплуатации:**
   - Разделяйте публичные имена (`app.example.com`), домен узлов (`ts.example.com`) и чисто внутренний `intra.example.com`.
   - При ненадёжной локальной LAN привязывайте бэкенд на `tag:srv` к `100.64.0.2` (а не `0.0.0.0`) и доверяйте заголовку `X-Forwarded-For` только от Tailscale-IP edge VPS.
   - Фильтр `not remote_ip 100.64.0.0/10` работает только при прямом приёме трафика на Caddy (без CDN-прокси перед ним) либо после настройки `trusted_proxies` в Caddy.
   - **Ловушка доступа в админку:** если открыть `https://app.example.com/admin/` через публичный DNS, трафик пойдёт через интернет с публичного IP провайдера, и Caddy вернёт `403` даже при включённом Tailscale. Для доступа к `@tailnetOnly` переопределите `app.example.com → <tailscale-ip-edge>` во внутреннем split-DNS или вынесите админку на `app.intra.example.com`. Готовый шаблон: [examples/edge-vps/Caddyfile](../examples/edge-vps/Caddyfile).

### 2.2 Высоконагруженные `subnet-router` и site-to-site без SNAT

- **UDP GRO forwarding (ядро Linux ≥ 6.2):** на шлюзах с высокой нагрузкой включите агрегацию UDP на физическом сетевом интерфейсе (не на `tailscale0`), отключив `rx-gro-list`, чтобы избежать тихих потерь пакетов на границе TUN:
  ```bash
  NETDEV=$(ip -o route show default | awk '{print $5}' | head -n1)
  sudo ethtool -K "$NETDEV" rx-udp-gro-forwarding on rx-gro-list off
  ```
  Настройки `ethtool` сбрасываются после перезагрузки, а `networkd-dispatcher` на минимальных ОС часто отсутствует — закрепите команду через `/etc/systemd/system/tailscale-ethtool.service` (`Type=oneshot`, `After=network-online.target`; шаблон: [examples/systemd/tailscale-ethtool.service](../examples/systemd/tailscale-ethtool.service)).
- **MTU / PMTUD в site-to-site:** интерфейс `tailscale0` использует MTU `1280` против `1500` в LAN. Если промежуточный фаервол режет ICMP `Fragmentation Needed`, мелкие пакеты идут, а HTTPS/SSH зависают. Включите TCP MSS clamping и сохраните правило (`iptables-persistent` / `netfilter-persistent save`, либо `nftables` `tcp flags syn tcp option maxseg size set rt mtu`):
  ```bash
  sudo iptables -t mangle -A FORWARD -p tcp --tcp-flags SYN,RST SYN -j TCPMSS --clamp-mss-to-pmtu
  ```
- **Асимметричная маршрутизация без SNAT (`--snat-subnet-routes=false`):** добавьте на основном роутере офиса статические маршруты для `100.64.0.0/10` и удалённых LAN через локальный IP `subnet-router`. На multi-homed Linux-шлюзах переведите RPF в мягкий режим (`net.ipv4.conf.all.rp_filter = 2`), иначе ядро отбросит ответные пакеты.
- **Отказоустойчивые пары `subnet-router`:** поднимите в том же филиале второй шлюз с тем же префиксом `10.42.0.0/24` (отключив на обоих `--accept-routes=false`). Встроенный HA-пробинг Headscale `0.29.9` (`node.routes.ha`, интервал 10 с, таймаут 5 с) переключит трафик автоматически.

### 2.3 Пересекающиеся подсети филиалов (`NETMAP` 1:1 NAT вместо `4via6`)

В Headscale нет полноценного `4via6` из Tailscale SaaS для одинаковых LAN `192.168.1.0/24` / `10.0.0.0/24`. Рабочие обходы:
1. **Stateless 1:1 `NETMAP` на `subnet-router` филиала:** отобразите конфликтующую `192.168.1.0/24` в уникальную виртуальную `/24` (`10.142.1.0/24`) и анонсируйте `10.142.1.0/24`:
   ```bash
   sudo iptables -t nat -A PREROUTING -d 10.142.1.0/24 -j NETMAP --to 192.168.1.0/24
   sudo iptables -t nat -A POSTROUTING -s 192.168.1.0/24 -j NETMAP --to 10.142.1.0/24
   ```
2. **Локальный бастион / reverse proxy** внутри конфликтной LAN для публикации конкретных HTTP/SSH-целей без маршрутизации подсети.

### 2.4 Точечный egress без полного `0.0.0.0/0` (альтернатива App Connectors)

В Headscale нет доменных App Connectors. Когда нужен корпоративный белый IP только для партнёрских/банковских API без заворачивания видеозвонков через VPS:
1. **Точечные маршруты `/32` или `/24`:** анонсируйте с `subnet-router` VPS только IP-диапазоны нужных API вместо `0.0.0.0/0`.
2. **Внутренний HTTP/SOCKS5-прокси:** привяжите Squid/Tinyproxy/Caddy `forwardproxy` строго к `100.64.x.x:3128` на `tag:exit` и настройте PAC-правила в браузере/приложении только для целевых доменов.

### 2.5 Kubernetes + Headscale `0.29.x` (без Tailscale SaaS Operator)

Официальный Tailscale Kubernetes Operator опирается на OAuth-клиенты Tailscale Cloud API (совместимость с Headscale начинается в `0.30.x` `/api/v2`). На `0.29.x` используйте официальный образ `tailscale/tailscale:stable` (`containerboot`) с `TS_AUTHKEY`, `TS_KUBE_SECRET`, `TS_ROUTES` и `TS_EXTRA_ARGS="--login-server=https://hs.example.com"`:

1. **Паттерн sidecar:** контейнер `tailscale` рядом с приложением в поде; `TS_KUBE_SECRET` (нужны RBAC-права `get/create/update/patch` на `Secrets`) сохраняет идентичность узла при рестартах.
2. **In-cluster `subnet-router`:** отдельный под с `TS_ROUTES` анонсирует Pod/Service CIDR и приватный `kube-apiserver`, чтобы `kubectl` работал без публикации `:6443` в интернет.

Готовый манифест `Deployment` + RBAC: [examples/k8s-sidecar/](../examples/k8s-sidecar/).

### 2.6 Встроенный стек Tailscale в Go-сервисах (`tsnet`)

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

- **Нет `Tailnet Lock`:** компрометация Headscale даёт контроль над `netmap` и ключами. Компенсируйте харденингом хаба, MFA на SSH/IdP и независимыми ключами OpenSSH (ECDSA P-384 / существующие Ed25519 / SSH CA) с гибридным PQ KEX.
- **Нет `postures`, `srcPosture` и `ipsets`** (`docs/ref/policy.md` в `v0.29.9`): проверяйте состояние устройств (шифрование диска, EDR) через Conditional Access на стороне IdP (Entra ID / Okta / Keycloak + MDM) и короткий `node.expiry` / `oidc.expiry`.

### 3.4 Харденинг OpenSSH и постквантовая крипто-агильность

- **Зачем это внутри tailnet на Headscale:** классический WireGuard (`Noise_IK` поверх X25519) сам по себе не даёт постквантового обмена ключами, а в Headscale `0.29.x` нет `Tailnet Lock` и раздачи PQ PSK. OpenSSH с гибридным PQ KEX защищает записанный трафик админ-сессий от атак *harvest now, decrypt later* (HNDL), а независимые ключи хостов/пользователей или SSH CA защищают от компрометации control plane.
- **Проверенный статус upstream (декабрь 2026):**
  - Коммит OpenSSH [`5b63da2`](https://github.com/openssh/openssh-portable/commit/5b63da24d393ec5f08ec4371e09b692fc86587a8) (2026-12-03, dev-ветка): меняет тип ключа `ssh-keygen` по умолчанию с Ed25519 на ECDSA P-384 (~192 бита классической стойкости; не является PQ). Доказательств взлома Ed25519 нет — не отзывайте существующие ключи Ed25519 массово только из-за этого коммита.
  - Upstream OpenSSH `10.6p2` (stable): поддерживает гибридную PQ-подпись `ssh-mldsa44-ed25519` (включая CA).
  - Коммит OpenSSH [`fc6f265`](https://github.com/openssh/openssh-portable/commit/fc6f265302adcbf88c5b4273e9cc9f4e5f81ab94) (2026-12-05, dev-ветка): добавляет `ssh-mldsa87-p384` / `ssh-mldsa87-p384-cert` (не включено по умолчанию; запрещено ставить master/nightly-сборки OpenSSH в продакшен).

| Профиль | KEX | Подпись хоста и пользователя | Целевой статус |
|---|---|---|---|
| `P0` | Классический | Классическая | Только документированное временное исключение |
| `P1` | Гибридный PQ (`mlkem768x25519-sha256`, fallback `sntrup761x25519-sha512@openssh.com`) | Классическая (`ssh-keygen -t ecdsa -b 384 -a 100` для новых ключей; существующие Ed25519 сохраняются) | Немедленная базовая цель |
| `P2` | Гибридный PQ | `ssh-mldsa44-ed25519` | После проверки стабильных пакетов с обеих сторон, CA и библиотек Go/Python/Node |
| `P3` | Гибридный PQ | `ssh-mldsa87-p384` | Будущая цель после зрелого стабильного релиза |

- **Read-only аудит и безопасное применение:**
  1. Инвентаризация локальных возможностей и эффективной конфигурации сервера (`ssh -V`, `ssh -Q kex`, `ssh -Q sig`, `sshd -t`, `sshd -T`, а для `Match`-блоков — `sshd -T -C user=...,host=...,addr=...`).
  2. Проверка согласованных алгоритмов без мультиплексирования в отдельной сессии:
     ```bash
     ssh -vv -o BatchMode=yes -o StrictHostKeyChecking=yes \
       -o ControlMaster=no -o ControlPath=none -o ConnectTimeout=10 user@host true
     ```
  3. Держите открытыми out-of-band консоль и живую сессию, делайте бэкап конфигов до правок, для админов хаба отдавайте приоритет аппаратным FIDO2-ключам (`ed25519-sk` / `ecdsa-sk`), не используйте `StrictHostKeyChecking=no` / `UserKnownHostsFile=/dev/null`, не удаляйте старые ключи до проверки новых в независимой сессии, не делайте автоматический downgrade алгоритмов при ошибке и распространяйте аудит крипто-агильности на TLS/Caddy, `age`-бэкапы и внутренние CA.

> *Атрибуция:* процесс аудита SSH/PQC по уровням P0–P3 и правила для агентов адаптированы для Headscale + Tailscale из *AI Agent SSH Security Standard v1.2* (2026-12-07), автор Mikhail Malyshev ([@tsingular](https://t.me/tsingular)), лицензия [CC BY 4.0](https://creativecommons.org/licenses/by/4.0/).

---

## 4. Отказоустойчивость, мультитенантность и масштаб (250–1000+ узлов)

### 4.1 Непрерывная репликация SQLite (Litestream → S3) и HA control plane

По `config-example.yaml` в `headscale@v0.29.9`, **PostgreSQL официально не рекомендуется** (оставлен для legacy; основной тестируемый бэкенд — SQLite WAL), а **active-active кластеризация не поддерживается** (состояние узлов и `netmap` живёт в памяти одного процесса).

- **Рекомендуемый HA (Active-Standby с Litestream → S3):** потоковая отправка SQLite WAL в 1–2 S3-совместимых бакета для RPO в секунды/минуты (шаблон: [examples/backups/litestream.yml](../examples/backups/litestream.yml)):
  ```yaml
  dbs:
    - path: /opt/headscale/data/db.sqlite
      replicas:
        - name: s3-primary
          type: s3
          bucket: headscale-backups
          path: headscale
          endpoint: https://s3.example.com
          region: us-east-1
          snapshot-interval: 1h
          retention: 24h
  ```
  Litestream реплицирует только `db.sqlite` и **не шифрует** WAL-сегменты на клиенте — включите SSE-KMS, запрет публичного доступа, Object Lock/версионирование, узкий IAM на префикс и передавайте S3-ключи через `EnvironmentFile` `0600`. Файлы `config.yaml`, `acl.hujson`, `noise_private.key` и `derp_server_private.key` сохраняйте отдельно (шифруйте через `age` или храните в менеджере секретов).
- **Legacy PostgreSQL (точные ключи `0.29.9`):** `host`, `port`, `name`, `user`, `pass`, `max_open_conns`, `max_idle_conns`, `conn_max_idle_time_secs`, `ssl` — строго в режиме **Active-Standby** (например, через `Keepalived`, чтобы в БД писал только один процесс).

### 4.2 Устранение SPOF и отдельные multi-region DERP (`derp.yaml`)

Убирайте единые точки отказа в таком порядке:
1. Второй узел `dns-02` в другой локации и оба IP в `dns.nameservers.split`.
2. Второй `subnet-router` в критичных филиалах.
3. Отдельный `derper` в другом регионе (через `derp.paths`) или резервные публичные DERP в `derp.urls`.

Пользовательские регионы в `/etc/headscale/derp.yaml` задаются с ID в диапазоне `900–999`:

```yaml
regions:
  900:
    regionid: 900
    regioncode: east
    regionname: "Relay East"
    nodes:
      - name: 900a
        regionid: 900
        hostname: derp-east.example.com
        ipv4: 203.0.113.20
        canport80: true
        stunport: 3478
        derpport: 443
  901:
    regionid: 901
    regioncode: west
    regionname: "Relay West"
    nodes:
      - name: 901a
        regionid: 901
        hostname: derp-west.example.com
        ipv4: 203.0.113.21
        canport80: true
        stunport: 3478
        derpport: 443
```

Запускайте `derper` с флагом `-verify-client-url=https://hs.example.com/verify`. Флаг `-verify-client-url-fail-open=false` запрещает ретрансляцию при падении Headscale (строгая безопасность); значение `true` при падении control plane превращает релей в открытый неаутентифицированный прокси.

### 4.3 Границы масштабирования, Bootstrapping Paradox и шардирование (500–1000+ узлов)

- **CPU и пересчёт `netmap`:** Headscale пересчитывает `netmap` на CPU при каждом изменении топологии (SQLite WAL при этом не является узким местом). Один хаб спокойно держит сотни статичных серверов, но при `~80+` часто меняющих сеть ноутбуках и телефонах нагрузка на CPU хаба заметно растёт.
- **Не используйте `autogroup:self` на больших флотах:** в `docs/ref/policy.md` (`v0.29.9`) прямо указано, что `autogroup:self` компилирует правила на каждый узел и грузит CPU хаба — заменяйте на явные правила по пользователям/группам.
- **Bootstrapping paradox:** при падении Headscale действующие P2P-туннели продолжают работать, но перезапущенные узлы не смогут получить `netmap` и ключи. Никогда не заворачивайте `hs.example.com` во внутренний split-DNS и держите резервную запись `hs.example.com` в `/etc/hosts` на критичных серверах.
- **Шардирование:** следите за `process_cpu_seconds_total` и `headscale_mapresponse_sent_total`; при росте динамичного флота выше ~250–500 узлов (или приближении к 1000) разносите независимые регионы/контуры по отдельным инстансам Headscale (`hs-eu.example.com`, `hs-us.example.com`) либо оценивайте кастомный патч `Indexed Peer Map` (см. [CASE_STUDIES.md](CASE_STUDIES.md)).

### 4.4 Мультитенантность, Users (Namespaces) и Ownscale

- **Один инстанс Headscale = один tailnet:** по архитектуре (см. FAQ Headscale) один инстанс управляет одной сетью: общим `100.64.0.0/10`, одним доменом MagicDNS, одним `acl.hujson` и одной БД.
- **Users (ранее *Namespaces*) ≠ полноценная мультитенантность:** несколько пользователей (`team-a`, `team-b`, `infra`) логически разделяют устройства **внутри одного tailnet** через `grants` в `acl.hujson`, но делят общий диапазон IP, MagicDNS, карту DERP и файл политики.
- **Варианты для настоящей мультитенантности (изолированные tailnet):**
  - **Отдельные инстансы Headscale:** по одному контейнеру Headscale + БД SQLite + поддомену (`hs-client-a.example.com`, `hs-client-b.example.com`) на тенанта за общим прокси Caddy/Traefik.
  - **[Ownscale](https://ownscale.net/) (`BSD-3-Clause`, ранняя ветка `v0.1.x`):** open-source сервер координации и веб-консоль поверх Headscale для запуска **множества изолированных организаций (tailnet) на одном сервере** (`Caddy` + процесс `Ownscale`, SSO/passkeys, отдельный инстанс Headscale + SQLite на организацию, HTTP-туннели, репликация в S3/Azure/FTP).
    - *Ограничения (`v0.1.16`, декабрь 2026):* нет встроенного DERP; нет прямого `config.yaml` и API-ключей Headscale; образы только `linux/amd64`; роли RBAC пока равны `member`; нет автоимпорта из существующего Headscale; один аккаунт — одна организация; смена DNS/аутентификации перезапускает инстанс организации.

---

## 5. Переход на Headscale `0.30.x` и E2E-репетиция

`v0.30.0-beta.1` — пререлиз; переводите продакшен на `0.30.x` только после выхода стабильного релиза и подтверждения совместимости Web UI (Headplane) и ваших скриптов.

**Перед обновлением:**
1. Обновитесь до последнего `0.29.x` — прямой апгрейд на `0.30` поддерживается только с `0.29.x`.
2. Снимите бэкап БД: миграция необратима (таблицы ключей сливаются в `credentials` и удаляются; откат возможен только восстановлением БД вместе с образом `0.29.9`).
3. Обновите все клиенты Tailscale минимум до `v1.86.0`.
4. Убедитесь, что все узлы имеют адреса внутри `100.64.0.0/10` и `fd7a:115c:a1e0::/48` (если ранее меняли `prefixes`, выполните `headscale nodes backfillips` ещё на `0.29` — в `0.30` команда удалена).
5. Заранее проверьте конфиг бинарником `0.30` без остановки сервера: `headscale check all /etc/headscale/config.yaml` (в `0.30` конфиг строго типизирован).
6. Отрепетируйте обновление в тестовом Docker Compose: поднимите `0.29.9` с двумя тестовыми контейнерами Tailscale, снимите срез `users`/`nodes`/`machine_key`/`node_key`/IP, переключите образ на целевой `0.30.x` и убедитесь, что узлы вернулись в `online`, ключи/IP не изменились, а `tailscale ping` и `ping` проходят (готовый стенд: [examples/e2e-upgrade-test](../examples/e2e-upgrade-test/)).

**Ключевые breaking changes:**
- **Полная переработка CLI без переходного периода:** удалены флаги `--identifier`, `--name`, `--prefix`, `--auth-id`, `-f`; `--expiration` заменён на `--expiry`. CLI отказывается работать с сервером другой major/minor версии, а поля `-o json` переименованы.

| Было (`0.29.x`) | Стало (`0.30.x`) |
|---|---|
| `headscale configtest` | `headscale check all` |
| `headscale policy check -f acl.hujson` | `headscale check policy acl.hujson` |
| `headscale health` *(в т.ч. Docker healthcheck)* | `headscale debug health` |
| `headscale preauthkeys create -u 1` | `headscale auth keys create <user>` |
| `headscale apikeys create` | `headscale api keys create` |
| `headscale nodes list-routes` | `headscale nodes routes list` |
| `headscale nodes approve-routes -i 4 -r ...` | `headscale nodes routes set 4 ...` |

- **API и gRPC:** gRPC удалён; `/api/v1` объявлен устаревшим (удаление в `0.33`); добавлен совместимый Tailscale API (`/api/v2`) и OAuth-клиенты.
- **Политики и маршруты:** в `grants.ip` допускается по одному порту или диапазону на элемент (`"tcp:80", "tcp:443"` вместо `"tcp:80,443"`); теги из auth-ключа должны существовать в `tagOwners` на момент регистрации; для `exit-node` должны быть одобрены **оба** маршрута `0.0.0.0/0` и `::/0`.
- **Ключи:** каждый нужный старый ключ нужно использовать хотя бы раз на `0.30`/`0.31` (перехэширование с bcrypt на SHA-256), а legacy-ключи (`prefix.secret`, `hskey-auth-legacy-*`) перевыпустить до `0.32`.

**Что нового в `0.30.x`:** встроенный ACME DNS-01 для `tailscale cert` / `tailscale serve`, `node.device_approval`, удалённое обновление клиентов (`headscale nodes update-client`), проба готовности `/ready` (HTTP `503` при старте/остановке) и перезагрузка TLS-сертификатов по `SIGHUP`.
