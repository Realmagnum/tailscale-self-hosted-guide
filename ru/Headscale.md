# Self-hosted Tailscale на базе Headscale: развёртывание и эксплуатация

🌐 [English version](../Headscale.md) · **Русский**

**Стек:** `Headscale 0.29.9` · `Tailscale (stable)` · `Caddy` или `Traefik` · опционально `Headplane 0.8.3` и `AdGuard Home`.

Задача: объединить серверы в разных ЦОД, офисные подсети и рабочие станции сотрудников в единую частную сеть (tailnet), чтобы внутренние сервисы открывались по HTTPS на собственном поддомене (`https://wiki.intra.example.com`) без публикации в интернет и без зависимости от облака Tailscale Inc.

> Все адреса и домены в примерах условные: замените `example.com`, `203.0.113.10` и `10.42.0.0/24` на свои значения.

### Актуальность версий

| Компонент | Целевая ветка | Проверено на | Примечания |
|---|---|---|---|
| **Headscale** | `0.29.x` | `0.29.9` | Актуально на декабрь 2026; переход на `0.30.x` требует адаптации CLI и конфига (см. раздел 9) |
| **Tailscale (клиенты)** | `stable` | `1.106.x` | Не ниже `1.104.4` (фиксы `TS-2026-014..017`); Headscale `0.29.6+` отклоняет `< v1.80.0`; для `0.30.x` минимум `v1.86.0` |
| **Headplane** *(опц.)* | `0.8.x` | `0.8.3` | Полная совместимость с Headscale `0.29.x`, встроенная защита от скомпрометированных CA eMudhra (`0.8.2+`) |
| **AdGuard Home** *(опц.)* | `v0.107.x` | `v0.107.79` | Используется как split-DNS для `intra.example.com` |

### Быстрая навигация по сценариям

| Сценарий / тема | Где смотреть |
|---|---|
| Компактный **All-in-One** на одном VPS | [Раздел 2](#2-подготовка-инфраструктуры) и [Раздел 5](#вариант-б-split-dns-через-adguard-home-масштабируемый-вариант) |
| **OIDC** и подключение **Windows / macOS / Mobile** | [Раздел 4](#4-доступ-подключение-узлов-и-политика-grants) |
| Публикация через **Edge VPS** из-за CGNAT/NAT | [Раздел 5](#публикация-выбранных-сервисов-в-интернет-сценарий-edge-vps) и [examples/edge-vps](../examples/edge-vps/Caddyfile) |
| **Proxmox LXC / Docker** subnet-router и MTU/GRO | [Раздел 6](#6-филиалы-subnet-router-и-точка-выхода-exit-node) |
| Веб-консоль **Headplane 0.8.3** | [Раздел 7](#7-веб-интерфейс-управления-headplane--опционально) и [examples/hub-traefik-headplane](../examples/hub-traefik-headplane/) |
| **Бэкапы (`age`), Litestream S3 и восстановление DR** | [Раздел 9](#бэкапы-и-аварийное-восстановление-dr) и [examples/backups](../examples/backups/) |
| Обновление до **Headscale `0.30.x`** и E2E-репетиция | [Раздел 9](#нюансы-будущего-перехода-на-headscale-030x-по-данным-v0300-beta1) и [examples/e2e-upgrade-test](../examples/e2e-upgrade-test/) |
| **4-слойная диагностика и Troubleshooting** | [Раздел 10](#10-приёмка-и-устранение-неполадок-troubleshooting) |
| **Продакшен-кейсы и сценарии (CI/CD, Egress, IoT)** | [ru/CASE_STUDIES.md](CASE_STUDIES.md) |
| **Трек 3: GitOps, IaC, K8s, `tsnet`, Prometheus, HA и 1000+ узлов** | [ru/ADVANCED.md](ADVANCED.md) |
| **Сравнение с альтернативами (`NetBird`, `Nebula`, `Yggdrasil` и др.)** | [ru/ALTERNATIVES.md](ALTERNATIVES.md) |
| **Глоссарий терминов (NAT, DERP, ACL, mesh)** | [ru/GLOSSARY.md](GLOSSARY.md) |

---

## 1. Архитектура: как элементы связаны

```text
                    ┌─────────────────── Интернет ───────────────────┐
                    │  TCP/443 (HTTPS+WSS)   UDP/3478 (STUN)  TCP/80 │
                    │                        ▼                       │
                    │         ┌─────────────────────────────┐        │
                    │         │   Хаб VPS (203.0.113.10)    │        │
                    │         │   вне tailnet ИЛИ all-in-one│        │
                    │         │   (с --accept-dns=false)    │        │
                    │         │  Caddy / Traefik (TLS)      │        │
                    │         │   ├─ headscale :8080        │        │
                    │         │   │   └─ embedded DERP /derp│        │
                    │         │   └─ headplane :3000 /admin │        │
                    │         └──────────────┬──────────────┘        │
                    └────────────────────────┼───────────────────────┘
                                             │ Control Protocol (HTTPS/WSS, POST + Upgrade)
       ┌──────────────────┬──────────────────┼──────────────────┬──────────────────┐
       ▼                  ▼                  ▼                  ▼                  ▼
  Сервер wiki-01     Ноутбук/ПК         Узел dns-01       subnet-router       exit-node
  100.64.0.2         100.64.0.3         100.64.0.1        LAN 10.42.0.0/24    (шлюз выхода)
       │                  │                  ▲
       │   Data plane:    │                  │ Split DNS (intra.example.com)
       └────── WireGuard P2P (UDP 41641) ────┘
               или резервный DERP (TCP 443 через хаб)

Разрешение имён на клиенте:
  запрос ──► 100.100.100.100 (MagicDNS)
               ├─ *.ts.example.com    ──► Headscale (IP узлов tailnet)
               ├─ *.intra.example.com ──► extra_records ИЛИ AdGuard (100.64.0.1:53)
               └─ остальной интернет  ──► локальный DNS провайдера/офиса
```

### Роли компонентов

| Компонент | Зачем нужен | Где работает |
|---|---|---|
| **Headscale** | Control plane: регистрирует узлы, выдаёт IP из `100.64.0.0/10`, распространяет открытые ключи, карту сети (netmap), маршруты, DNS и политику доступа. | Хаб VPS, `:8080` внутри |
| **Reverse proxy** (`Caddy` / `Traefik`) | Терминирует TLS на `:443`, проксирует WebSocket с `POST` и `Upgrade: tailscale-control-protocol` в Headscale. | Хаб VPS, `:80`/`:443` |
| **Embedded DERP + STUN** | STUN (`3478/udp`) помогает узлам определить внешний адрес за NAT. Если прямой UDP не пробился, DERP (`443/tcp` через `/derp`) ретранслирует зашифрованный трафик. | Хаб VPS, внутри Headscale |
| **Клиент Tailscale** | Поднимает WireGuard-туннели между узлами, перехватывает DNS на `100.100.100.100`. | Каждый узел сети |
| **AdGuard Home** *(опционально)* | Split-DNS для корпоративной зоны `intra.example.com`, когда имён много или они часто меняются. | Отдельный узел `dns-01` внутри tailnet **или** сам хаб в сценарии all-in-one |
| **Subnet-router** | Linux-шлюз в офисе/ЦОД, открывающий доступ к LAN (`10.42.0.0/24`) для устройств без клиента Tailscale. | Узел в целевой LAN |
| **Exit-node** | Точка выхода в интернет для узлов в ненадёжных сетях. | Выделенный VPS/узел |
| **Headplane** *(опционально)* | Веб-интерфейс поверх API Headscale (узлы, ключи, маршруты). | Хаб VPS, `:3000` (`/admin`) |

### Правило трёх доменов

Разделяйте зоны с первого дня, чтобы отказ внутреннего DNS не сломал управляющий канал:

1. `hs.example.com` — **публичный FQDN хаба**. Единственная публичная `A`-запись (`203.0.113.10`, `AAAA` только при рабочем IPv6). Строго **DNS-only** (без Cloudflare Proxy и CDN): проксирование ломает `POST`-апгрейд WebSocket в протоколе управления и DERP.
2. `ts.example.com` — **внутренний домен узлов** (`dns.base_domain`, MagicDNS). Никогда не публикуйте его во внешнем DNS и не заводите публичный wildcard `*.ts.example.com`. Иначе при сбое MagicDNS клиенты начнут стучаться на публичный IP вместо `100.64.x.x`.
3. `intra.example.com` — **домен внутренних сервисов** (`wiki.intra.example.com`). Отделён от `example.com`, чтобы при падении внутреннего DNS не отваливался резолв `hs.example.com` и публичного сайта компании.

### Три этапа внедрения

1. **Пилот:** один VPS (хаб), один сервер приложения и один ноутбук. Проверка связности и прав доступа.
2. **Сервисы и филиалы:** публикация сервисов на `intra.example.com`, подключение офисных подсетей через subnet-router, при необходимости — Headplane и exit-node.
3. **Эксплуатация:** автоматические бэкапы, мониторинг data plane, устранение единых точек отказа (SPOF).

### Мультитенантность, Users (Namespaces) и Ownscale

- **Один инстанс Headscale = один tailnet:** По архитектуре (см. FAQ Headscale) один инстанс управляет одной сетью: общим адресным пространством `100.64.0.0/10`, одним доменом MagicDNS (`base_domain`), одним файлом политики (`acl.hujson`) и одной базой данных.
- **Users (ранее *Namespaces*, режим «multi-user») ≠ полноценная мультитенантность:** В ранних версиях Headscale эта сущность называлась **Namespaces**, в `0.29.x` — **Users** (`headscale users create`). Несколько пользователей (`team-a`, `team-b`, `infra`) позволяют логически разделить устройства **внутри одного tailnet** и разграничить трафик между ними через `grants` в `acl.hujson`. Но полноценной мультитенантности здесь нет: все пользователи делят общий диапазон IP, суффикс MagicDNS, настройки DNS, карту DERP и единый файл политики, без изолированной админки и отдельной БД на тенанта.
- **Варианты для настоящей мультитенантности (изолированные tailnet для разных команд или клиентов):**
  - **Отдельные инстансы Headscale:** по одному контейнеру Headscale + БД SQLite + поддомену (`hs-client-a.example.com`, `hs-client-b.example.com`) на каждого тенанта за общим прокси Caddy/Traefik. Сохраняет полный контроль над `config.yaml`, встроенным DERP и API Headscale / Headplane.
  - **[Ownscale](https://ownscale.net/) (`BSD-3-Clause`, ранняя ветка `v0.1.x`):** open-source сервер координации и веб-консоль поверх Headscale для запуска **множества изолированных организаций (tailnet) на одном сервере**.
    - *Как устроен:* два контейнера (`Caddy` + один процесс `Ownscale`), которые обслуживают веб-консоль (`console.<BASE_DOMAIN>`) с SSO/passkeys, **отдельный инстанс Headscale и БД SQLite на каждую организацию** (`<org>.<BASE_DOMAIN>`), встроенные HTTP-туннели (`<subdomain>-<org>.<CONTENT_DOMAIN>`) и непрерывную репликацию SQLite в S3/Azure/FTP.
    - *Ограничения (`v0.1.16`, декабрь 2026):* нет встроенного DERP (используются DERP Tailscale, `ownscale.net` или свой отдельный `derper`); нет прямого `config.yaml` и API-ключей Headscale (настройки через консоль / `osa headscale`, нет `override_local_dns`, фиксированы диапазоны IP и срок ключей 180 дней); образы только `linux/amd64`; роли RBAC (`network_admin`, `it_admin`, `auditor`) пока равны `member`; нет автоимпорта из существующего Headscale (узлы перерегистрируются, политика переносится вручную); один аккаунт — одна организация; смена настроек DNS/аутентификации перезапускает инстанс Headscale этой организации.

---

## 2. Подготовка инфраструктуры

1. **Хаб (VPS):** современный Linux со статическим публичным IPv4 и установленным Docker Compose v2. Выберите одну из двух схем:
   - **Вариант 1 — раздельный (официально рекомендуемый по FAQ Headscale):** хаб VPS остаётся вне tailnet (`Headscale` + прокси + `Headplane`), а `AdGuard Home` (`dns-01`) и веб-сервисы живут на узлах внутри tailnet.
   - **Вариант 2 — компактный all-in-one на одном VPS (проверенный на практике):** на том же VPS дополнительно ставится клиент `tailscale` (получает `100.64.0.1`) и `AdGuard Home` (`network_mode: host`, слушает `100.64.0.1:53`). Один сервер закрывает хаб, DERP, split-DNS, внутренний reverse proxy и локальную канарейку data plane (`tailscale ping --tsmp`).
   - **Четыре обязательных правила для all-in-one** (без них сработают конфликты из FAQ):
     1. На клиенте Tailscale хаба **всегда** `--accept-dns=false` (исключает DNS-петлю на самом хабе).
     2. **Не включать** на хабе `--advertise-routes` (`subnet-router`) и `--advertise-exit-node` — для этого используйте отдельные узлы.
     3. Порт `53/tcp+udp` привязывать **строго** к `100.64.0.1` и `127.0.0.1` — публичный IP хаба на порту `53` должен быть закрыт на IPv4 и IPv6. На Ubuntu с `systemd-resolved` порт `127.0.0.53:53` занят, поэтому привязывайте AdGuard к `100.64.0.1:53`, а не к `0.0.0.0:53`.
     4. Официально совмещение не поддерживается FAQ Headscale: при нетипичной маршрутизации на хабе проверяйте `ip route show table 52`.
2. **Сетевой экран хаба:**
   - Разрешите из интернета: `443/tcp` (HTTPS + DERP), `3478/udp` (STUN), `80/tcp` (только если используете ACME HTTP-01).
   - Закройте от интернета: `53/tcp+udp`, `8080`, `9090` (метрики), `50443` (gRPC), `3000` (Headplane).
   - **Важно про Docker и UFW:** Docker пробрасывает опубликованные порты через `iptables` в обход правил `ufw`. Внутренние порты либо не публикуйте в `ports:` вообще (оставляя только в Docker-сети), либо биндите строго на `127.0.0.1:<port>:<port>`. Проверьте это на IPv4 и IPv6.
3. **Проверка адресного пространства:** Tailscale использует `100.64.0.0/10` (CGNAT) и `fd7a:115c:a1e0::/48`. Убедитесь, что в офисах и других VPN этот диапазон не занят. Другие диапазоны для узлов tailnet использовать нельзя.

---

## 3. Развёртывание Headscale и встроенного DERP (Пилот)

Создайте рабочие каталоги на хабе и ограничьте права:

```bash
mkdir -p /opt/headscale/{config,data,run}
chmod 700 /opt/headscale/data
```

### Конфигурация `/opt/headscale/config/config.yaml`

Ниже — полный самодостаточный конфиг для **Headscale 0.29.9**. Не копируйте `config-example.yaml` вслепую: в нём указан демонстрационный IP `198.51.100.1` в `derp.server`, который при забывании ломает ретрансляцию.

```yaml
server_url: https://hs.example.com
listen_addr: 0.0.0.0:8080
metrics_listen_addr: 0.0.0.0:9090
grpc_listen_addr: 127.0.0.1:50443
grpc_allow_insecure: false

# Трафик с Caddy на хосте в bridge-контейнер приходит с адреса шлюза Docker-сети, а не с 127.0.0.1.
# 127.0.0.1/32 работает только при network_mode: host или установке Headscale на хост.
trusted_proxies:
  - 127.0.0.1/32
  - 172.28.0.0/24
  - 172.18.0.0/16

noise:
  private_key_path: /var/lib/headscale/noise_private.key

prefixes:
  v4: 100.64.0.0/10
  v6: fd7a:115c:a1e0::/48
  allocation: sequential

database:
  type: sqlite
  sqlite:
    path: /var/lib/headscale/db.sqlite
    write_ahead_log: true
    wal_autocheckpoint: 1000

policy:
  mode: file
  path: /etc/headscale/acl.hujson

derp:
  server:
    enabled: true
    region_id: 999
    region_code: corp
    region_name: "Corporate DERP"
    verify_clients: true
    private_key_path: /var/lib/headscale/derp_server_private.key
    stun_listen_addr: "0.0.0.0:3478"
    automatically_add_embedded_derp_region: true
    ipv4: 203.0.113.10
    # ipv6: 2001:db8::10   # добавляйте только при рабочем IPv6
  # [] = только свой DERP (автономия, но SPOF).
  # Для резерва добавьте https://controlplane.tailscale.com/derpmap/default
  urls: []
  paths: []
  auto_update_enabled: false

dns:
  magic_dns: true
  base_domain: ts.example.com
  # false сохраняет локальный DNS офисов и captive portals;
  # при true в 0.29.9 обязателен непустой список nameservers.global
  override_local_dns: false
  nameservers:
    global: []
    split: {}
  extra_records: []

unix_socket: /var/run/headscale/headscale.sock
unix_socket_permission: "0770"

log:
  level: info
  format: text

logtail:
  enabled: false
taildrop:
  enabled: true
auto_update:
  enabled: false
disable_check_updates: true
```

### Варианты обратного прокси и `compose.yaml`

#### Вариант 1: Caddy на хосте (проще для чистого VPS)

Установите Caddy и запишите `/etc/caddy/Caddyfile`:

```caddyfile
http://hs.example.com {
    handle /generate_204 {
        respond 204
    }
    handle * {
        redir https://{host}{uri}
    }
}

hs.example.com {
    reverse_proxy 127.0.0.1:8080 {
        header_up True-Client-IP {remote_host}
        header_up X-Real-IP {remote_host}
    }
}
```

Примените `sudo systemctl reload caddy`. В `/opt/headscale/compose.yaml` используйте:

```yaml
services:
  headscale:
    image: headscale/headscale:0.29.9
    container_name: headscale
    restart: unless-stopped
    command: serve
    ports:
      - "3478:3478/udp"
      - "127.0.0.1:8080:8080"
      - "127.0.0.1:9090:9090"
    volumes:
      - ./config:/etc/headscale
      - ./data:/var/lib/headscale
      - ./run:/var/run/headscale
    healthcheck:
      test: ["CMD", "headscale", "health"]
      interval: 30s
      timeout: 5s
      retries: 3
      start_period: 15s
    networks:
      - headscale-net

networks:
  headscale-net:
    ipam:
      config:
        - subnet: 172.28.0.0/24
```

#### Вариант 2: Действующий Traefik (Docker-сеть `proxy`)

```yaml
services:
  headscale:
    image: headscale/headscale:0.29.9
    container_name: headscale
    restart: unless-stopped
    command: serve
    ports:
      - "3478:3478/udp"
    volumes:
      - ./config:/etc/headscale
      - ./data:/var/lib/headscale
      - ./run:/var/run/headscale
    healthcheck:
      test: ["CMD", "headscale", "health"]
      interval: 30s
      timeout: 5s
      retries: 3
      start_period: 15s
    networks:
      - proxy
    labels:
      - traefik.enable=true
      - traefik.http.routers.headscale.rule=Host(`hs.example.com`)
      - traefik.http.routers.headscale.entrypoints=websecure
      - traefik.http.routers.headscale.tls.certresolver=le
      - traefik.http.routers.headscale.priority=10
      - traefik.http.services.headscale.loadbalancer.server.port=8080

networks:
  proxy:
    external: true
```

> Если используете Nginx: обязательно включите `proxy_http_version 1.1`, `proxy_buffering off` и проброс заголовков `Upgrade` / `Connection` (для `tailscale-control-protocol`).

### Первый запуск и проверка

Сначала запретите весь трафик по умолчанию, проверьте конфиг через `run --rm` (контейнер ещё не запущен, поэтому `exec` здесь не сработает) и поднимите сервис:

```bash
cd /opt/headscale
echo '{"grants":[]}' > config/acl.hujson
docker compose run --rm headscale configtest
docker compose up -d

curl -fsS https://hs.example.com/health
# Ожидается: {"status":"pass"}

curl -fsS -o /dev/null -w 'derp=%{http_code}\n' https://hs.example.com/derp/probe
# Ожидается: derp=200 (обычный GET на /derp отдаёт 426 — это норма)

ss -lunp | grep 3478
# Ожидается: слушающий сокет 0.0.0.0:3478

# Удобный алиас для текущей сессии на хабе
hs() { docker compose -f /opt/headscale/compose.yaml exec headscale headscale "$@"; }
```

---

## 4. Доступ, подключение узлов и политика Grants

Headscale различает два типа узлов:
- **Личные устройства** (ноутбуки, телефоны) — привязаны к пользователю (`anna@`).
- **Серверы и шлюзы** — привязаны к тегу (`tag:srv`, `tag:dns`, `tag:router`) и числятся под системным владельцем `tagged-devices`. Их ключи не истекают по таймеру.

Создайте пользователей:

```bash
hs users create infra
hs users create anna
```

### Настройка политики Grants (`/opt/headscale/config/acl.hujson`)

Настройте политику до регистрации узлов, чтобы `tagOwners` уже существовал к моменту подключения тегированных серверов. Вместо устаревшего блока `acls` используйте `grants`. **Важно:** тегированные узлы (`tag:srv`) не наследуют права пользователя — входящий доступ к ним нужно разрешать в `grants` явно, иначе `tailscale ping` будет работать, а новые входящие TCP-соединения заблокируются.

```jsonc
{
  "tagOwners": {
    "tag:srv": ["infra@"],
    "tag:dns": ["infra@"],
    "tag:router": ["infra@"],
    "tag:exit": ["infra@"]
  },
  "groups": {
    "group:admins": ["infra@"],
    "group:users": ["anna@"]
  },
  "grants": [
    // Администраторам — полный доступ к серверам и шлюзам
    {
      "src": ["group:admins"],
      "dst": ["tag:srv", "tag:dns", "tag:router", "tag:exit"],
      "ip": ["*"]
    },
    // Сотрудникам — только HTTPS к серверам приложений и DNS к узлу dns-01
    {
      "src": ["group:users"],
      "dst": ["tag:srv"],
      "ip": ["tcp:443"]
    },
    {
      "src": ["group:users"],
      "dst": ["tag:dns"],
      "ip": ["udp:53", "tcp:53"]
    }
  ]
}
```

Проверьте политику и примените её без перезапуска сервера:

```bash
hs policy check -f /etc/headscale/acl.hujson
# На остановленном сервере добавьте: --bypass-grpc-and-access-database-directly
docker compose -f /opt/headscale/compose.yaml kill -s HUP headscale
```

> **Ограничение OIDC по группам:** Headscale поддерживает вход пользователей через OIDC (Keycloak, Authentik, Entra ID, Google), **но проброс групп OIDC в ACL/grants ещё не реализован** (запланирован на этап `v0.33`). Ведите `groups` в `acl.hujson`.

Минимальный блок `oidc:` для `/opt/headscale/config/config.yaml` (`0.29.9`):

```yaml
oidc:
  only_start_if_oidc_is_available: false   # false не даст временному сбою IdP заблокировать старт Headscale
  issuer: "https://auth.example.com/application/o/headscale/"
  client_id: "headscale"
  client_secret_path: /etc/headscale/oidc_secret
  expiry: 180d
  use_expiry_from_token: false
  allowed_domains: ["example.com"]
  pkce:
    enabled: true
    method: S256
```

### Подключение серверов и клиентов

Установите клиент Tailscale (строго канал **stable**, чётные минорные версии). На Linux включите службу: `sudo systemctl enable --now tailscaled`.

```bash
# Debian / Ubuntu — явный stable-репозиторий apt (рекомендуется для серверов)
. /etc/os-release
curl -fsSL "https://pkgs.tailscale.com/stable/${ID}/${VERSION_CODENAME}.noarmor.gpg" \
  | sudo tee /usr/share/keyrings/tailscale-archive-keyring.gpg >/dev/null
curl -fsSL "https://pkgs.tailscale.com/stable/${ID}/${VERSION_CODENAME}.tailscale-keyring.list" \
  | sudo tee /etc/apt/sources.list.d/tailscale.list >/dev/null
sudo apt-get update && sudo DEBIAN_FRONTEND=noninteractive NEEDRESTART_MODE=a apt-get install -y tailscale
sudo systemctl enable --now tailscaled
# Альтернатива: проверить и запустить официальный установщик:
# curl -fsSL https://tailscale.com/install.sh -o install-tailscale.sh && less install-tailscale.sh && sudo sh install-tailscale.sh
```

**Windows, macOS, iOS и Android:**
- **Windows:** выполните `tailscale login --login-server=https://hs.example.com`. Для раскатки через GPO/MDM задайте строковый параметр `REG_SZ` `LoginURL` = `https://hs.example.com` в `HKLM\SOFTWARE\Tailscale IPN`.
- **macOS:** Option-клик по иконке в меню-баре → **Debug → Custom Login Server**, либо `defaults write io.tailscale.ipn.macos ControlURL https://hs.example.com` (для Standalone-сборки используется `io.tailscale.ipn.macsys` или MDM-профиль).
- **iOS / Android:** в меню входа выберите **Use alternate server** → `https://hs.example.com` (на мобильных требуется публично доверенный TLS-сертификат на `hs.example.com`; самоподписанные не принимаются).

**Способ А: по pre-auth ключу (для серверов и автоматизации)**

```bash
# На хабе: ключ для тегированного сервера (одноразовый, --user не нужен; тег подтянется из ключа)
hs preauthkeys create --tags tag:srv --expiration 1h
# Для CI-раннеров и временных контейнеров (автоудаление после остановки) добавьте --ephemeral:
hs preauthkeys create --ephemeral --tags tag:srv --expiration 1h

# На сервере wiki-01 (флаг --advertise-tags не нужен: тег берётся из authkey; он обязателен только при интерактивной регистрации)
sudo tailscale up --login-server=https://hs.example.com --hostname=wiki-01 --authkey=<PREAUTH_KEY>
```

Для личного устройства сначала узнайте числовой `ID` пользователя, затем выпустите ключ:

```bash
hs users list
hs preauthkeys create --user <USER_ID> --expiration 1h
```

**Способ Б: интерактивная регистрация (для сотрудников)**

```bash
# На ноутбуке (Windows/macOS — без sudo, через CLI или GUI настройки custom server)
sudo tailscale up --login-server=https://hs.example.com --hostname=anna-pc
```

Клиент выведет ссылку со строкой `auth-id`. Сверьте её с сотрудником и подтвердите на хабе:

```bash
hs auth register --auth-id <AUTH_ID> --user anna
```

Проверьте список узлов и выданные адреса:

```bash
hs nodes list
# На сервере wiki-01 (например, 100.64.0.2):
tailscale ip -4
```

**Миграция с Tailscale SaaS:** автоматического переноса базы нет — узлы перерегистрируются с нуля, а политики переносятся в `grants` вручную. Уже подключённый к облачному Tailscale клиент молча игнорирует `--login-server`, пока вы не разлогините его:

```bash
sudo tailscale logout
sudo tailscale up --login-server=https://hs.example.com --reset
```

### Проверка пилота с ноутбука

```bash
tailscale status
tailscale ping wiki-01.ts.example.com
tailscale debug derp corp
tailscale netcheck
```

В выводе `netcheck` должен появиться ваш регион `corp` с реальной задержкой. Команда `tailscale ping` проверяет связность туннеля; доступ к прикладному порту `443` проверяется на следующем шаге.

---

## 5. Внутренний DNS и публикация сервисов на своём поддомене

На сервере `wiki-01` (`100.64.0.2`) поднимите HTTPS-прокси (Caddy, Nginx или Traefik), который слушает `100.64.0.2:443` для `wiki.intra.example.com` и проксирует трафик в локальное приложение (`http://127.0.0.1:3000`). TLS-сертификат выпустите через **ACME DNS-01** (открывать порт 80/443 в интернет при этом не нужно) или внутренний УЦ, которому доверяют устройства компании.

Выберите один из двух способов разрешения имени `wiki.intra.example.com`:

### Вариант А: встроенные записи Headscale (простой старт)

Подходит, если сервисов немного и они меняются редко (поддерживаются только `A` и `AAAA`).

В `/opt/headscale/config/config.yaml`:

```yaml
dns:
  magic_dns: true
  base_domain: ts.example.com
  override_local_dns: false
  extra_records:
    - name: "wiki.intra.example.com"
      type: "A"
      value: "100.64.0.2"
```

Либо вынесите записи в JSON-файл `extra_records_path: /var/lib/headscale/extra-records.json` — Headscale отслеживает его по контрольной сумме и применяет изменения без рестарта.

Примените конфиг: `hs configtest && docker compose restart headscale`.

### Вариант Б: Split-DNS через AdGuard Home (масштабируемый вариант)

Подходит, когда сервисов много, нужны CNAME/шаблоны или уже есть корпоративный DNS. Если до этого использовали Вариант А, очистите дублирующие записи (`extra_records: []`).

1. Подключите отдельный узел `dns-01` с тегом `tag:dns` (например, `100.64.0.1`) и **отключите на нём приём DNS из tailnet**, чтобы избежать петли:
   ```bash
   sudo tailscale set --accept-dns=false
   ```
2. Установите AdGuard Home. В `AdGuardHome.yaml` привяжите DNS-слушатель (`dns.bind_hosts`) строго к `[100.64.0.1, 127.0.0.1]` (порт `53`), а веб-интерфейс (`http.address`) оставьте на `127.0.0.1:3000`. Задайте внешние апстримы (например, `1.1.1.1`, `9.9.9.9`).
3. В разделе **Фильтры → Перезапись DNS** добавьте `wiki.intra.example.com → 100.64.0.2`.
4. На хабе в `/opt/headscale/config/config.yaml` пропишите split-зону:
   ```yaml
   dns:
     magic_dns: true
     base_domain: ts.example.com
     override_local_dns: false
     nameservers:
       global: []
       split:
         intra.example.com:
           - 100.64.0.1
   ```
5. Перезапустите Headscale и проверьте с ноутбука:
   ```bash
   dig +short @100.64.0.1 wiki.intra.example.com
   ```

**Для сценария all-in-one (AdGuard Home на самом хабе):**
1. Подключите хаб в tailnet с тегом `tag:dns` и отключённым приёмом DNS:
   ```bash
   sudo tailscale up --login-server=https://hs.example.com --hostname=hub-dns --accept-dns=false --authkey=<PREAUTH_KEY>
   ```
2. Поднимите AdGuard Home в `host`-сети (`/opt/adguardhome/compose.yaml`):
   ```yaml
   services:
     adguardhome:
       image: adguard/adguardhome:v0.107.79
       container_name: adguardhome
       restart: unless-stopped
       network_mode: host
       volumes:
         - ./work:/opt/adguardhome/work
         - ./conf:/opt/adguardhome/conf
   ```
3. В `AdGuardHome.yaml` задайте `dns.bind_hosts: [100.64.0.1, 127.0.0.1]` и `http.address: 127.0.0.1:3000` (или `100.64.0.1:3001`, но не `0.0.0.0`). После перезагрузки VPS контейнер может стартовать раньше интерфейса `tailscale0` — проверяйте `ss -lunp | grep 100.64.0.1:53` (либо добавьте `After=tailscaled.service` для Docker).

> **Главные грабли DNS:**
> - На Linux-клиентах при использовании корпоративного DNS включите `sudo tailscale set --accept-dns=true`.
> - Не вешайте split-DNS на корневой домен `example.com`, если на нём же висит `hs.example.com`: при падении `dns-01` клиенты не смогут переподключиться к хабу.

### Публикация выбранных сервисов в интернет (сценарий Edge VPS)

Если внутренние сервисы (`n8n`, `Nextcloud`, `Vaultwarden`, клиентские порталы) работают за CGNAT или офисным NAT, их можно избирательно вывести в интернет через небольшой публичный **Edge VPS** (`tag:edge`) — без проброса входящих портов на офисном роутере и без раскрытия его реального IP:

```text
Интернет (HTTPS :443) ──► Edge VPS (Caddy, tag:edge) ══ WireGuard tailnet ══► Backend (tag:srv, 100.64.0.2:5678)
                            │                                                     (за CGNAT/NAT,
                            └─ /admin/*, /webhook/* только с 100.64.0.0/10         входящие порты закрыты)
```

1. **Разделение или совмещение с хабом:** предпочтительно вынести `edge-proxy` на отдельный VPS. При совмещении на хабе (all-in-one) **всегда** подключайте VPS с `--accept-dns=false` (иначе возникнет DNS-петля) и не анонсируйте с него маршруты или `exit-node`. Запускайте Caddy на хосте или с `network_mode: host`, чтобы он напрямую видел `tailscale0` (`100.64.x.x`).
2. **Политика `grants` по принципу минимальных привилегий (`acl.hujson`):** разрешите `tag:edge` доступ **только** к конкретным портам публикуемых приложений на `tag:srv` (никогда `tcp:22` или `*`). При компрометации публичного VPS злоумышленник не попадёт по SSH на внутренние серверы и в другие подсети:
   ```jsonc
   {
     "tagOwners": {
       "tag:edge": ["infra@"],
       "tag:srv": ["infra@"]
     },
     "grants": [
       // Edge VPS видит ТОЛЬКО порты публикуемых приложений — без SSH (22) и LAN-подсетей
       {
         "src": ["tag:edge"],
         "dst": ["tag:srv"],
         "ip": ["tcp:5678", "tcp:8080"]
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
           path /admin/* /webhook/*
           not remote_ip 100.64.0.0/10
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

---

## 6. Филиалы (Subnet-router) и точка выхода (Exit-node)

### Подключение локальной сети филиала (Subnet-router)

Если в офисе есть принтеры, NAS или серверы, куда нельзя поставить Tailscale, поднимите в этой LAN один Linux-шлюз (`branch-gw`, тег `tag:router`) с подсетью `10.42.0.0/24`. Подсети разных филиалов не должны пересекаться.

1. **На шлюзе `branch-gw`** включите форвардинг пакетов и анонсируйте маршрут:
   ```bash
   cat <<'EOF' | sudo tee /etc/sysctl.d/99-tailscale-forward.conf
   net.ipv4.ip_forward = 1
   net.ipv6.conf.all.forwarding = 1
   EOF
   sudo sysctl --system

   sudo tailscale set --advertise-routes=10.42.0.0/24
   ```
2. **На хабе** найдите ID шлюза и одобрите маршрут:
   ```bash
   hs nodes list-routes
   hs nodes approve-routes --identifier <ID> --routes 10.42.0.0/24
   ```
   *(Чтобы не одобрять маршруты вручную, добавьте в `acl.hujson` секцию `"autoApprovers": {"routes": {"10.42.0.0/24": ["tag:router"]}}`.)*
3. **На Linux-клиентах** сотрудников включите приём маршрутов: `sudo tailscale set --accept-routes=true` (Windows, macOS, iOS и Android принимают их автоматически).
4. **В `acl.hujson`** разрешите нужные порты к целевому адресу в LAN (например, `"dst": ["10.42.0.20"]`, `"ip": ["tcp:443"]`).

По умолчанию шлюз делает SNAT: устройства в LAN видят трафик как исходящий от локального IP шлюза. Для двусторонней связи двух офисных LAN без SNAT настройте встречные маршруты на шлюзах и отключите SNAT (`--snat-subnet-routes=false`).

**Скорость и подводные камни Linux `subnet-router`:**
- **UDP GRO forwarding (ядро Linux ≥ 6.2):** на шлюзах с высокой нагрузкой включите агрегацию UDP на физическом сетевом интерфейсе (не на `tailscale0`), отключив `rx-gro-list`, чтобы избежать тихих потерь пакетов на границе TUN:
  ```bash
  NETDEV=$(ip -o route show default | awk '{print $5}' | head -n1)
  sudo ethtool -K "$NETDEV" rx-udp-gro-forwarding on rx-gro-list off
  ```
  Настройки `ethtool` сбрасываются после перезагрузки, а `networkd-dispatcher` на минимальных ОС часто отсутствует — закрепите команду через `systemd`-юнит `/etc/systemd/system/tailscale-ethtool.service` (`Type=oneshot`, `After=network-online.target`; шаблон: [examples/systemd/tailscale-ethtool.service](../examples/systemd/tailscale-ethtool.service)).
- **MTU / PMTUD в site-to-site:** интерфейс `tailscale0` использует MTU `1280` против `1500` в LAN. Если промежуточный фаервол режет ICMP `Fragmentation Needed`, мелкие пакеты идут, а HTTPS/SSH зависают. Включите TCP MSS clamping на шлюзе и сохраните правило после перезагрузки (`iptables-persistent` / `netfilter-persistent save`, либо `nftables` `tcp flags syn tcp option maxseg size set rt mtu`):
  ```bash
  sudo iptables -t mangle -A FORWARD -p tcp --tcp-flags SYN,RST SYN -j TCPMSS --clamp-mss-to-pmtu
  ```
- **Асимметричная маршрутизация без SNAT (`--snat-subnet-routes=false`):** добавьте на основном роутере офиса статические маршруты для `100.64.0.0/10` и удалённых LAN через локальный IP `subnet-router`. На multi-homed Linux-шлюзах переведите RPF в мягкий режим (`net.ipv4.conf.all.rp_filter = 2`), иначе ядро отбросит ответные пакеты.
- **Выделенный чистый LXC/VM (не ставьте на Docker-хосты и гипервизоры):** Docker переводит политику цепочки `FORWARD` в `DROP` (блокируя транзит `tailscale0 ↔ LAN` без явных правил в `DOCKER-USER`) и смешивает legacy `iptables` с `nftables` дистрибутива. При конфликте бэкендов netfilter задайте `TS_DEBUG_FIREWALL_MODE=auto|iptables|nftables` в `/etc/default/tailscaled`. Вынос шлюза в отдельный минимальный LXC/VM убирает конфликты фаервола, не рвёт доступ в LAN при рестарте контейнеров и упрощает миграцию между гипервизорами.
- **Локальные фаерволы (`ufw` / `firewalld`):** даже при `net.ipv4.ip_forward=1` `ufw` режет транзит при `DEFAULT_FORWARD_POLICY="DROP"` в `/etc/default/ufw`, а `firewalld` требует `firewall-cmd --permanent --add-masquerade`.
- **Непривилегированный LXC / Proxmox (Tailscale KB1130):** пробросьте `/dev/net/tun` в `/etc/pve/lxc/<CTID>.conf` (`lxc.cgroup2.devices.allow: c 10:200 rwm` и `lxc.mount.entry: /dev/net/tun dev/net/tun none bind,create=file`, либо `pct set <CTID> --dev0 /dev/net/tun --features nesting=1`). Не используйте `--tun=userspace-networking` для `subnet-router` — он не управляет маршрутами ядра и сильно режет скорость.
- **Не включайте `--accept-routes=true` внутри анонсируемой LAN:** на Linux `--accept-routes` по умолчанию `false`, чтобы избежать петель. Включение на самом `subnet-router` или на Linux-хостах внутри `10.42.0.0/24` приводит к перехвату локального трафика таблицей `table 52` (`ip route show table 52`).
- **Ловушка `ts-forward` / `ts-input` для хостов LAN со своим клиентом Tailscale:** если на Linux/Docker-хосте в LAN уже стоит свой клиент Tailscale, его LAN-IP будет недоступен через `subnet-router`, потому что возвратные пакеты к `100.64.0.0/10` уходят в `tailscale0` и отбрасываются правилом `ts-forward` (а `ts-input` при `netfilter-mode=on` дропает пакеты от `100.64.0.0/10`, пришедшие не с `tailscale0`). Ходите к таким узлам напрямую по их Tailscale IP (`100.64.x.x`), а `subnet-router` используйте для устройств без клиента.
- **Закрепляйте `ip_forward=1` и следите за `--stateful-filtering`:** при `net.ipv4.ip_forward=0` в LXC трафик в LAN и split-DNS к внутреннему резолверу тихо теряются даже при одобренном маршруте (ребут LXC не поможет — запишите в `/etc/sysctl.d/99-tailscale-forward.conf`). Держите `--stateful-filtering=false` (по умолчанию), если не нужно отбрасывать входящие потоки из tailnet.

Для отказоустойчивости поднимите в том же филиале второй шлюз с тем же префиксом `10.42.0.0/24` (отключив на обоих шлюзах `--accept-routes=false`). В Headscale 0.29.9 встроенный HA-пробинг (`node.routes.ha`, интервал 10 с, таймаут 5 с) автоматически переключит трафик на резервный шлюз при отказе основного.

### Точка выхода в интернет (Exit-node)

1. На выделенном сервере (`tag:exit`) включите `ip_forward=1` (как выше) и анонсируйте выход:
   ```bash
   sudo tailscale set --advertise-exit-node
   ```
2. На хабе одобрите маршрут по умолчанию (`::/0` одобрится автоматически):
   ```bash
   hs nodes list-routes
   hs nodes approve-routes --identifier <ID> --routes 0.0.0.0/0
   ```
3. В `acl.hujson` обязательно разрешите выход через `autogroup:internet`:
   ```jsonc
   {"src": ["group:users"], "dst": ["autogroup:internet"], "ip": ["*"]}
   ```
4. На клиенте: `sudo tailscale set --exit-node=<exit-ip> --exit-node-allow-lan-access`.

> **Заметка про IPv6 / NAT64:** добавляйте `AAAA`-запись для `hs.example.com` только когда и `:443/tcp`, и STUN `:3478/udp` (`derp.server.ipv6`) реально работают по IPv6 — иначе мобильные сети с IPv6-only не проходят STUN и застревают в DERP. При маршрутизации IPv6 через `exit-node` настройте маскарадинг IPv6 (`ip6tables`/`nftables`) наряду с IPv4.

---

## 7. Веб-интерфейс управления (Headplane — опционально)

Headplane (`0.8.3`) даёт веб-консоль для просмотра узлов, ключей и маршрутов.

1. Выпустите API-ключ Headscale (показывается один раз):
   ```bash
   hs apikeys create --expiration 90d
   ```
2. Создайте `/opt/headscale/headplane/config.yaml` (`cookie_secret` сгенерируйте ровно на 32 символа, например `openssl rand -hex 16`, а в `compose.yaml` обязательно смонтируйте постоянный том `- ./headplane/data:/var/lib/headplane`):
   ```yaml
   server:
     host: "0.0.0.0"
     port: 3000
     base_path: "/admin"
     base_url: "https://hs.example.com"
     cookie_secret: "<32-символьный-случайный-ключ>"
     cookie_secure: true
     data_path: "/var/lib/headplane"

   headscale:
     url: "http://headscale:8080"
     public_url: "https://hs.example.com"
     config_path: "/etc/headscale/config.yaml"

   integration:
     docker:
       enabled: false
   ```
   Добавьте сервис `headplane` в `/opt/headscale/compose.yaml` (полный пример Traefik + Headplane: [examples/hub-traefik-headplane](../examples/hub-traefik-headplane/)):
   ```yaml
     headplane:
       image: ghcr.io/tale/headplane:0.8.3
       container_name: headplane
       restart: unless-stopped
       ports:
         - "127.0.0.1:3000:3000"   # уберите ports:, если используете Traefik в общей Docker-сети proxy
       volumes:
         - ./headplane/config.yaml:/etc/headplane/config.yaml:ro
         - ./headplane/data:/var/lib/headplane
         - ./config/config.yaml:/etc/headscale/config.yaml:ro
       healthcheck:
         test: ["CMD", "wget", "-qO-", "http://127.0.0.1:3000/admin/healthz"]
         interval: 30s
         timeout: 5s
         retries: 3
   ```
   Для Caddy на хосте добавьте блок `/admin*` внутри `hs.example.com { ... }` перед основным `reverse_proxy 127.0.0.1:8080`:
   ```caddyfile
   handle /admin* {
       # Ограничьте по доверенным IP или закройте через basic_auth / proxy SSO
       reverse_proxy 127.0.0.1:3000
   }
   ```
3. **Безопасность Headplane:**
   - Оставляйте `integration.docker.enabled: false` и **не монтируйте `/var/run/docker.sock`** — доступ к сокету Docker эквивалентен правам `root` на хосте.
   - Следите, чтобы порт `3000` совпадал в трёх местах: `server.port`, healthcheck контейнера и `loadbalancer.server.port` в Traefik.
   - В Traefik задайте роуту `/admin` приоритет выше основного роута Headscale (например, `priority=20` против `10`).
   - Закройте доступ к `/admin` по IP доверенной сети или через SSO/BasicAuth на прокси.

---

## 8. Информационная безопасность

**Модель угроз:** компрометация Headscale даёт атакующему контроль над картой сети и ключами. DERP видит только метаданные соединений, но не расшифровывает трафик. Subnet-router является точкой входа в офисную LAN.

### Обязательные меры

1. **Политика default-deny с первого дня:** без файла политики Headscale разрешает всё всем. Начинайте с `{"grants":[]}` и открывайте доступ строго по связке `источник → назначение → порт`.
2. **Минимальная поверхность портов:** наружу смотрят только `443/tcp`, `3478/udp` и (при HTTP-01) `80/tcp`. Порты `8080`, `9090`, `50443`, `3000` и `53` не должны быть доступны из интернета. Проверяйте с внешней машины и по IPv4, и по IPv6.
3. **Отказ от встроенного Tailscale SSH без крайней необходимости:** в 2026 году критичные уязвимости экосистемы касались именно встроенного SSH (`TS-2026-009`, фикс в `1.98.9`; серия `TS-2026-014..017` «Tailworm», фикс в `1.104.4`). Используйте обычный OpenSSH поверх tailnet с ключами `ed25519`, ограничив `22/tcp` в `acl.hujson`.
4. **Защита DERP:** держите `verify_clients: true`, чтобы вашим ретранслятором не пользовались посторонние сети.
5. **Жизненный цикл ключей:**
   - Pre-auth ключи делайте одноразовыми и с коротким TTL (`1h`–`24h`), не храните их в Git и образах.
   - API-ключи выпускайте с ограниченным сроком (`90d`, не бессрочно) и отзывайте при смене персонала.
   - Файлы `noise_private.key` и `derp_server_private.key` храните с правами `600`.
6. **Реальные IP в логах:** настройте `trusted_proxies` в `config.yaml`, иначе в логах Headscale будет только IP вашего прокси, и расследование инцидентов станет невозможным.
7. **Авторизация на уровне приложений:** наличие доступа в tailnet не заменяет аутентификацию в самих сервисах (`wiki`, БД, админки).
8. **Оффбординг и потеря устройства:** при увольнении или утере ноутбука немедленно отзовите узел (`hs nodes expire --identifier <ID>`), закройте доступ в IdP/OIDC и отзовите активные сессии приложений.
9. **Базовый харденинг хаба и Edge VPS:** до отключения паролей SSH (`PasswordAuthentication no`, `PermitRootLogin prohibit-password`) проверьте непустой `authorized_keys` и откройте вторую SSH-сессию; включите `fail2ban` с нарастающим баном (`bantime.increment = true`); ограничьте размер `systemd-journald` (`/etc/systemd/journald.conf.d/size.conf`: `SystemMaxUse=500M`, `MaxRetentionSec=1month`), чтобы логи не забили диск VPS и не остановили SQLite; на VPS, входящем в tailnet, добавьте `ufw allow in on tailscale0`.

### Чек-лист перед допуском сотрудников (Security Gate)

- [ ] A-запись `hs.example.com` в режиме DNS-only (без CDN-прокси).
- [ ] Снаружи открыты только `443/tcp`, `3478/udp` (и `80/tcp` при HTTP-01); `8080/9090/3000/53` закрыты на IPv4 и IPv6.
- [ ] В `acl.hujson` задан default-deny и явные `grants` (нет `* → *`).
- [ ] В `config.yaml` настроен `trusted_proxies`, `verify_clients: true`, `logtail.enabled: false`.
- [ ] Бэкап `config/` и `data/` проверен тестовым восстановлением.

Для автоматической read-only проверки этого чек-листа на хабе запустите [headscale-audit.sh](skills/headscale-ops/scripts/headscale-audit.sh).

---

## 9. Эксплуатация, обновления, бэкапы и отказоустойчивость

### Версии и стратегия обновлений

- **Headscale (`0.29.x`):** фиксируйте тег образа (`headscale/headscale:0.29.9`), не используйте `:latest`. Автообновление допустимо только для **patch-релизов** внутри текущей минорной ветки (`0.29.8 → 0.29.9`) с задержкой ≥ 24 ч от публикации, автобэкапом SQLite (`.backup` + `PRAGMA integrity_check`), проверкой числа online-узлов через 20–30 с и автооткатом. Переход на следующую минорную ветку (`0.29 → 0.30`) делайте **вручную**, строго на одну ветку за шаг.
- **Headplane (`0.8.x`):** фиксируйте тег (`0.8.3` или минорный `0.8`, но не `:latest`). При смене минорной ветки (`0.6 → 0.7 → 0.8`) сверяйте `config.yaml` с `config.example.yaml` (перенос `integration.docker` в корень, обязательные `server.base_url` и `server.data_path`, удаление устаревшего `config_strict`). Для частного корпоративного УЦ передавайте `NODE_EXTRA_CA_CERTS` вместо пересборки образа.
- **Клиенты Tailscale:** держите на канале **stable**. Расхождение версий между старым Headscale и новым клиентом может сломать WireGuard handshake при живом control plane. На Linux настройте автообновление пакетов с откатом и `apt-mark hold` при сбое `tailscaled` (либо `unattended-upgrades` с `/etc/apt/apt.conf.d/51unattended-upgrades-tailscale`):
  ```apt
  Unattended-Upgrade::Origins-Pattern {
      "origin=Tailscale,site=pkgs.tailscale.com";
  };
  ```
  Рабочие станции Windows и macOS не должны отставать больше чем на одну минорную ветку от `stable`.

### Нюансы будущего перехода на Headscale 0.30.x (по данным `v0.30.0-beta.1`)

`v0.30.0-beta.1` — пререлиз; переводите продакшен на `0.30.x` только после выхода стабильного релиза и подтверждения совместимости Web UI (Headplane) и ваших скриптов.

**Перед обновлением:**
1. Обновитесь до последнего `0.29.x` — прямой апгрейд на `0.30` поддерживается только с `0.29.x`.
2. Снимите бэкап БД: миграция необратима (таблицы ключей сливаются в `credentials` и удаляются; откат возможен только восстановлением БД вместе с образом `0.29.9`).
3. Обновите все клиенты Tailscale минимум до `v1.86.0`.
4. Убедитесь, что все узлы имеют адреса внутри `100.64.0.0/10` и `fd7a:115c:a1e0::/48` (если ранее меняли `prefixes`, выполните `headscale nodes backfillips` ещё на `0.29` — в `0.30` команда удалена).
5. Заранее проверьте конфиг бинарником `0.30` без остановки сервера: `headscale check all /etc/headscale/config.yaml`. В `0.30` конфиг строго типизирован — неизвестный или удалённый ключ останавливает старт.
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

### Бэкапы и аварийное восстановление (DR)

Критичные данные: каталог `/opt/headscale/config/` (`config.yaml`, `acl.hujson`) и `/opt/headscale/data/` (`db.sqlite`, `noise_private.key`, `derp_server_private.key`). Потеря `noise_private.key` заставит перерегистрировать все узлы сети.

Для консистентного бэкапа SQLite без остановки сервиса используйте `.backup` вместо `cp` (прямое чтение или `cp` при записи вызывают ошибку `database is locked` или битый снимок). Установите пакеты `sqlite3` и `age`, проверяйте снимок через `PRAGMA integrity_check`, шифруйте архив и храните локально 14 дней (`/usr/local/sbin/headscale-backup.sh`, шаблон: [examples/backups/headscale-backup.sh](../examples/backups/headscale-backup.sh)):

```bash
#!/bin/sh
set -eu
DEST="/var/backups/headscale"
AGE_PUBKEY="age1YOUR_PUBLIC_KEY_HERE"
STAMP="$(date +%F-%H%M)"
TMPDIR="$(mktemp -d)"
trap 'rm -rf "$TMPDIR"' EXIT

mkdir -p "$DEST"
sqlite3 /opt/headscale/data/db.sqlite ".backup '$TMPDIR/db.sqlite'"
sqlite3 "$TMPDIR/db.sqlite" "PRAGMA integrity_check;" | grep -qx ok
tar -czf - \
  -C "$TMPDIR" db.sqlite \
  -C /opt/headscale/config config.yaml acl.hujson \
  -C /opt/headscale/data noise_private.key derp_server_private.key \
  | age -r "$AGE_PUBKEY" > "$DEST/headscale-$STAMP.tar.gz.age"

find "$DEST" -type f -name 'headscale-*.tar.gz.age' -mtime +14 -delete
```

Запускайте скрипт каждую ночь через `systemd` timer или `cron`, копируйте зашифрованные архивы вне хаба и проверьте восстановление на тестовой машине.

**Процедура восстановления (критично про WAL):**
1. Остановите Headscale: `docker compose -f /opt/headscale/compose.yaml down`.
2. Расшифруйте архив во временный каталог (`age -d -i /path/to/key.txt ... | tar -xzf - -C "$TMPDIR"`).
3. **Удалите старые `db.sqlite-wal` и `db.sqlite-shm`** из `/opt/headscale/data/` до копирования восстановленного `db.sqlite` (оставшиеся WAL/SHM-файлы повредят базу при старте).
4. Выставьте права (`chmod 700 /opt/headscale/data && chmod 600 /opt/headscale/data/*.key`) и проверьте конфиг (`docker compose run --rm headscale configtest`).
5. Запустите Headscale (`docker compose up -d`) и проверьте `curl -fsS https://hs.example.com/health`.

**Непрерывная репликация SQLite (Litestream → S3):** если нужен RPO в секунды/минуты вместо ночных снимков (или хаб работает на PaaS/эфемерном диске), подключите **Litestream** для потоковой отправки SQLite WAL в 1–2 S3-совместимых бакета:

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

Litestream реплицирует только `db.sqlite` — файлы `config.yaml`, `acl.hujson`, `noise_private.key` и `derp_server_private.key` сохраняйте отдельно (шифруйте через `age` или храните в менеджере секретов).

### Мониторинг и устранение SPOF

1. **Контролируйте не только control plane, но и data plane:** проверка `/health` подтверждает лишь живость API. Настройте регулярную канарейку с контрольного узла по реальному туннелю:
   ```bash
   tailscale ping --tsmp -c 1 --timeout 4s <peer-ip>
   ```
   Алерты отправляйте в Telegram/ntfy при 2+ провалах подряд. Если вы не разворачиваете Prometheus (`:9090/metrics`), дополните канарейку скриптом [headscale-node-probe.py](skills/headscale-ops/scripts/headscale-node-probe.py) раз в 5 минут через `systemd` timer: он проверяет `last_seen` узлов `tag:srv` через `headscale nodes list --output json` и шлёт алерт в `ntfy`/webhook *(в `0.30.x` имена полей `-o json` меняются)*.
2. **Убирайте единые точки отказа в таком порядке:**
   - Второй узел `dns-02` в другой локации и оба IP в `dns.nameservers.split`.
   - Второй `subnet-router` в критичных филиалах.
   - Отдельный `derper` в другом регионе (через `derp.paths`) или резервные публичные DERP в `derp.urls`, чтобы отказ одного VPS не прерывал связь за жёстким NAT.

**Пример карты для отдельных multi-region `derper` (`/etc/headscale/derp.yaml`):** пользовательские регионы задаются с ID в диапазоне `900–999`:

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

Запускайте `derper` с флагом `-verify-client-url=https://hs.example.com/verify`. Флаг `-verify-client-url-fail-open=false` запрещает ретрансляцию, если Headscale недоступен (строгая безопасность), а `true` сохраняет работу релея при временном простое control plane.

**Границы масштабирования и поведение при простое:**
- Headscale пересчитывает `netmap` на CPU при каждом изменении топологии (SQLite WAL при этом не является узким местом). Один хаб спокойно держит сотни статичных серверов, но при `~80+` часто меняющих сеть ноутбуках и телефонах нагрузка на CPU хаба заметно растёт.
- При падении Headscale действующие P2P-туннели продолжают работать, но перезапущенные узлы не смогут получить `netmap` и ключи. Чтобы не попасть в **bootstrapping paradox** (узел не может разрезолвить `hs.example.com` до подъёма VPN), никогда не заворачивайте `hs.example.com` во внутренний split-DNS и держите резервную запись `hs.example.com` в `/etc/hosts` на критичных серверах.

---

## 10. Приёмка и устранение неполадок (Troubleshooting)

### Чек-лист приёмки из внешней сети (мобильный интернет)

1. `tailscale status` — все нужные узлы `active` или `idle`.
2. `tailscale ping wiki-01.ts.example.com` — есть ответ (direct или через DERP `corp`).
3. `tailscale netcheck` — виден регион `corp` с адекватной задержкой.
4. `getent ahostsv4 wiki-01.ts.example.com` и `getent ahostsv4 wiki.intra.example.com` — оба имени отдают `100.64.0.2`.
5. `https://wiki.intra.example.com` открывается в браузере с валидным TLS.
6. Негативный тест: с устройства без прав в `acl.hujson` и из интернета без VPN сервис недоступен.

### Быстрая локализация: узел не виден

Чтобы не гадать, на каком слое оборвалась связь, проверьте четыре шага по порядку:

1. `tailscale ping <ip>` (disco) — проверяет, видят ли узлы друг друга через WireGuard или DERP.
2. `tailscale ping --icmp <ip>` — проверяет сквозной ICMP до ОС и наличие обратного маршрута в `netmap` пира.
3. `ping -4 <ip>` против `ping -6 <fd7a:...>` — отделяет поломку IPv6 от проблем с IPv4.
4. `curl -v` / `nc -vz <ip> <port>` — проверяет прикладной порт и локальный фаервол ОС.

Команды экстренного восстановления пути:
- `tailscale debug restun` — принудительно переустанавливает STUN/NAT-маппинг при смене шлюза или «прыгающих» портах.
- `tailscale debug force-prefer-derp 999` (сброс `0`) — проверка проблемы смешанного DERP (свой + публичный) без правки конфига сервера.
- Перезапуск демона на пирах при устаревшем `netmap`: `systemctl restart tailscaled` (Linux), `launchctl kickstart -k system/com.tailscale.tailscaled` (macOS), `Restart-Service Tailscale` (Windows).
- Сбор логов для разбора инцидента: `tailscale debug daemon-logs` и `tailscale bugreport`.

### Таблица диагностики

| Симптом | Что проверить | Решение |
|---|---|---|
| Регистрация зависла, `login-server` недоступен | `curl -fsS https://hs.example.com/health`, DNS (нет ли CDN-прокси), логи прокси | Отключите CDN-прокси на `A`-записи; проверьте проброс `Upgrade: tailscale-control-protocol` и порт `:8080` |
| `tailscale status` показывает `online`, но трафик не ходит | `tailscale ping --tsmp <ip>`, `tailscale netcheck`, версии клиента и Headscale | Обновите Headscale/клиенты до актуального `stable` (исправляет рассинхрон capability-версий) |
| `tailscale ping` проходит, а обычный `ping`, SSH, RDP или HTTPS — нет | Теги узла в `acl.hujson`, локальный фаервол ОС (`New-NetFirewallRule` на Windows) | Разрешите порт к `tag:srv` в `grants`; на Windows откройте входящие на интерфейсе `-InterfaceAlias Tailscale` только для нужных портов |
| На Windows `ping <имя>` не отвечает, хотя `ping -4 <ip>` работает | `ping -6 <fd7a:...>` и `nslookup <имя>` | Windows предпочитает `AAAA` (`fd7a:115c:a1e0::x`); почините ICMPv6/IPv6-путь или проверяйте явно по `-4` |
| Плавающая связность при смешанном DERP, смене сети или соседнем VPN | Разные home DERP, смена шлюза в логах, наличие ZeroTier / TUN-прокси | Проверьте `tailscale debug force-prefer-derp 999` (или оставьте `urls: []`), выполните `tailscale debug restun`, временно отключите соседний оверлей |
| Постоянно `relay`, нет прямого P2P | `tailscale netcheck` на обоих узлах, `ss -lunp \| grep 3478` на хабе | Откройте `3478/udp` на хабе; симметричный NAT на обоих концах — норма, трафик пойдёт через DERP |
| `tailscale netcheck` не видит свой DERP | `curl -fsS -o /dev/null -w '%{http_code}\n' https://hs.example.com/derp/probe` | Добейтесь кода `200`, проверьте `ipv4:` в `derp.server` и отсутствие демо-IP `198.51.100.1` |
| По IP открывается, по имени `*.intra` или `*.ts` — нет | `tailscale dns status`, `dig @100.64.0.1 <имя>`, публичный DNS на wildcard | Удалите публичный wildcard `*.ts.example.com`; на Linux включите `--accept-dns=true`; на `dns-01` — `--accept-dns=false` |
| Имя резолвится, сайт не открывается | `curl -v --resolve wiki.intra.example.com:443:100.64.0.2 https://wiki.intra.example.com/` | Таймаут → проверьте `acl.hujson` и firewall; `Connection refused` → прокси на `wiki-01`; `502` → приложение |
| Маршрут филиала не работает | `hs nodes list-routes`, `sysctl net.ipv4.ip_forward` на шлюзе, `tailscale set --accept-routes=true` на Linux | Включите `ip_forward=1`, одобрите маршрут на хабе, разрешите целевой IP в `acl.hujson` |
| `ping` через subnet-router идёт, а HTTPS/SSH зависают | PMTUD (`1280`/`1500`) и настройки `ethtool` на физическом NIC шлюза | Включите TCP MSS clamping (`--clamp-mss-to-pmtu`) и `ethtool -K <nic> rx-udp-gro-forwarding on rx-gro-list off` |
| В site-to-site без SNAT (`--snat-subnet-routes=false`) нет обратного трафика | Статический маршрут на роутере офиса и `sysctl net.ipv4.conf.all.rp_filter` | Пропишите обратный маршрут через LAN-IP шлюза и задайте `rp_filter = 2` на Linux-шлюзе |
| Exit-node не выпускает в интернет | `hs nodes list-routes` (`0.0.0.0/0`), `ip_forward=1` на exit-node, `acl.hujson` | Одобрите `0.0.0.0/0` и добавьте правило с `"dst": ["autogroup:internet"]` в `grants` |
| Headscale не стартует после правки конфига | `docker compose run --rm headscale configtest` | При `override_local_dns: true` задайте `nameservers.global`; при пустом `derp.urls` включите `derp.server.enabled: true` |
| `tailscale up --login-server=...` не выводит ссылку регистрации или уходит в Tailscale SaaS | `tailscale status` (клиент остался в старом tailnet) | Выполните `sudo tailscale logout`, затем `sudo tailscale up --login-server=https://hs.example.com --reset` |
| Клиент отклонён из-за версии (`0.29.6+` требует `≥ v1.80.0`, `0.30.x` требует `≥ v1.86.0`) | `tailscale version` на клиенте и логи Headscale | Обновите клиент до актуального `stable` (`≥ 1.104.4`) |
| Ошибка `database is locked` в логах Headscale | `lsof /opt/headscale/data/db.sqlite` (сторонний скрипт/бэкап) | Уберите прямое чтение `db.sqlite`; снимайте бэкап только через `sqlite3 ... ".backup ..."` |
| LAN-IP Linux/Docker-хоста недоступен через `subnet-router`, хотя соседние IP в LAN работают | Есть ли на этом хосте свой клиент Tailscale (`tailscale status`); проверьте `ts-forward`/`ts-input` | Ходите к узлам со своим клиентом Tailscale напрямую по их Tailscale IP (`100.64.x.x`), а не по LAN-IP через `subnet-router` |
| `tailscaled` не стартует в Proxmox LXC или `subnet-router` теряет весь транзитный трафик | `/dev/net/tun`, `sysctl net.ipv4.ip_forward`, `iptables -L FORWARD -nv`, `/etc/default/ufw`, `ip route show table 52` | Пробросьте `/dev/net/tun` в LXC, вынесите `subnet-router` с Docker-хоста в чистый LXC/VM, закрепите `ip_forward=1`, согласуйте `ufw`/`firewalld`/`TS_DEBUG_FIREWALL_MODE`, держите `--accept-routes=false` внутри анонсируемой LAN |
| Headplane не открывается или не видит узлы | Порт `3000` в конфиге/Traefik/healthcheck, срок API-ключа (`hs apikeys list`) | Синхронизируйте порт `3000`, задайте приоритет роута `/admin` выше основного, перевыпустите API-ключ |

---

## 11. Первоисточники

- Headscale: [требования](https://headscale.net/stable/setup/requirements/), [обновление](https://headscale.net/stable/setup/upgrade/), [DNS](https://headscale.net/stable/ref/dns/), [DERP](https://headscale.net/stable/ref/derp/), [политики](https://headscale.net/stable/ref/policy/), [маршруты](https://headscale.net/stable/ref/routes/), [FAQ](https://headscale.net/stable/about/faq/).
- Tailscale: [бюллетени безопасности](https://tailscale.com/security-bulletins), [Grants](https://tailscale.com/docs/features/access-control/grants), [Subnet routers](https://tailscale.com/kb/1019/subnets), [Unprivileged LXC](https://tailscale.com/kb/1130/lxc-unprivileged).
- Headplane: [документация и конфигурация](https://headplane.net/configuration/).
- Ownscale: [документация](https://ownscale.net/docs/), [ограничения](https://ownscale.net/docs/reference/limitations/).
