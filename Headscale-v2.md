# Self-hosted Tailscale-сеть на Headscale — практическое руководство

> Назначение: развернуть собственный координационный сервер **Headscale** (open-source control plane для клиентов Tailscale) и объединить в одну частную сеть узлы в разных локациях (офисы, VPS, ЦОД, домашние/мобильные машины), не завися от Tailscale Inc.
> Версия документа: **вторая, независимая** (первая, «Единая сеть для офисов и серверов» — [Headscale.md](Headscale.md)).
> Формат: уровни зрелости **L0 → L3** (от «минимально работает» к «эксплуатируем как прод»), затем отдельные разделы: **Troubleshooting** и **Безопасность**.
> Все имена/адреса — плейсхолдеры: `hub.example.com` — публичный FQDN сервера, `203.0.113.10` — его публичный IP, `ts.example.com` — внутренний базовый домен MagicDNS.

---

## 0. Карта системы: что с чем связано

```text
                 ┌────────────────────── интернет ──────────────────────┐
                 │   TCP/443 (HTTPS+WSS)   UDP/3478 (STUN)   TCP/80(ACME)│
                 │                     ▼                                │
                 │      ┌──────────────────────────────────┐            │
                 │      │        hub (VPS, 203.0.113.10)    │            │
                 │      │  Traefik/Caddy  → TLS + маршруты │            │
                 │      │   ├─ headscale  :8080 (control)  │            │
                 │      │   │    └─ embedded DERP /derp     │            │
                 │      │   ├─ headplane  :3000 /admin     │            │
                 │      │   └─ AdGuard Home  :53 (split DNS)│           │
                 │      └──────────────┬───────────────────┘            │
                 └─────────────────────┼────────────────────────────────┘
                                       │  Tailscale Control Protocol (HTTPS/WSS, POST + Upgrade)
        ┌───────────────┬──────────────┼────────────────┬───────────────┐
        ▼               ▼              ▼                ▼               ▼
   узел A (VPS)   ноутбук/ПК     subnet-router     exit-node      мобильный
   100.64.0.1     100.64.0.2     LAN 10.10.20.0/24                (CGNAT)
   │                              │
   │  data plane: WireGuard P2P (UDP 41641) — прямой канал; при NAT-блокировке — DERP relay (тот же 443)
   ▼
   внутренние сервисы в LAN (порты, веб, SSH, БД) — доступны через subnet-router без установки клиента

DNS-путь внутри tailnet:
  приложение → 100.100.100.100 (MagicDNS) → headscale: *.ts.example.com → IP узлов
                                           → split: *.example.com → AdGuard → внутренние A-записи / upstream
```

**Роли компонентов:**

| Компонент | Что делает | Где живёт |
|---|---|---|
| **headscale** | Выдаёт узлам конфигурацию сети (netmap), управляет ключами, IP, ACL. *Control plane.* | хаб, Docker, порт 8080 только внутри |
| **Traefik / Caddy / nginx** | Терминирует TLS, отдаёт `hub.example.com` наружу, проксирует WebSocket (`Upgrade: tailscale-control-protocol`) | хаб, 80/443 |
| **embedded DERP + STUN** | Резервный релей (если P2P не пробился) и STUN для NAT-traversal. *Data plane, fallback.* | хаб, 443 (через тот же TLS) + 3478/udp |
| **Headplane** | Веб-админка (ноды, ключи, пользователи, маршруты) поверх API Headscale | хаб, `/admin`, за Traefik |
| **AdGuard Home / CoreDNS** | Split-DNS: внутренние имена `*.example.com` → приватные IP | хаб, слушает только tailnet-IP/lo |
| **Tailscale-клиент (узел)** | Ставится на машины; при `--advertise-routes` становится **subnet-router**, при `--advertise-exit-node` — **exit-node** | каждый узел |
| **MagicDNS (`100.100.100.100`)** | Виртуальный резолвер на каждом клиенте: отдаёт `*.ts.example.com` и per-node имена + пересылает split-домены | внутри клиента |

**Ключевые принципы:**
* **Наружу торчит только хаб**: TCP/443, UDP/3478, TCP/80 (только для ACME). Порт 8080, 9090, 3000 — только внутри Docker-сети/loopback.
* **Клиентам нужен только FQDN хаба**, публичный DNS нужен ровно на одну A-запись (`hub.example.com` → 203.0.113.10). Она должна быть **DNS-only** (без Cloudflare-проксирования): прокси ломает WebSocket/`tailscale-control-protocol` и DERP.
* **Имена узлов (`*.ts.example.com`, имена машин в MagicDNS) не публикуются в публичном DNS** — они живут только внутри tailnet.
* **Контроль — не равно данные**: трафик между узлами идёт напрямую (WireGuard P2P) или через DERP; control-сервер видит только метаданные сети.

---

## L0. Базовый формат: «работает за час»

**Что нужно:** VPS с публичным IPv4 (желательно и IPv6), домен, Docker + Traefik/Caddy. Хаб держите вне tailnet: Headscale и клиент Tailscale на одной ОС официально не поддерживаются (ломаются subnet-router, DERP и MagicDNS).

### 1. DNS
1. В DNS-провайдере: `A hub.example.com → 203.0.113.10`, **proxied = off** (DNS-only).
2. Отдельный поддомен для внутренних имён: `ts.example.com` (например, для `*.ts.example.com`). В публичной зоне он не обязателен; но удобно держать его отдельно, чтобы отличать внутренние имена от публичных. (Не заводите wildcard `*.example.com` на хаб, если публичный сайт на том же домене — он перехватит внутренние имена MagicDNS.)

### 2. Каталоги и конфиг
```bash
mkdir -p /opt/headscale/{config,data,run}
```
`/opt/headscale/config/config.yaml` — минимум для работы:
```yaml
server_url: https://hub.example.com
listen_addr: 0.0.0.0:8080
metrics_listen_addr: 0.0.0.0:9090
database:
  type: sqlite
  sqlite:
    path: /var/lib/headscale/headscale.db
noise:
  private_key_path: /var/lib/headscale/noise_private.key
prefixes:
  v4: 100.64.0.0/10
  v6: fd7a:115c:a1e0::/48
dns:
  base_domain: ts.example.com
  magic_dns: true
  override_local_dns: true
  nameservers:
    global: [1.1.1.1, 8.8.8.8]
log:
  level: info
derp:
  # Минимальный рабочий вариант: карта DERP Tailscale Inc.
  # Без неё сервер 0.29.9 падает при старте: "initial DERPMap is empty, Headscale requires at least one entry".
  # Свой embedded DERP (см. L2) добавляется к ней автоматически.
  urls:
    - https://controlplane.tailscale.com/derpmap/default
  auto_update_enabled: false
```
> Сверяйтесь с `config-example.yaml` ровно того тега, что стоит у вас: между версиями были несовместимые переименования (например, `randomize_client_port` и `ephemeral_node_inactivity_timeout` в 0.29).

### 3. docker-compose (минимальный, за Traefik)
```yaml
services:
  headscale:
    image: headscale/headscale:0.29.9     # всегда pin, не :latest
    container_name: headscale
    restart: unless-stopped
    command: serve
    volumes:
      - ./config:/etc/headscale
      - ./data:/var/lib/headscale
      - ./run:/var/run/headscale
    labels:
      - traefik.enable=true
      - traefik.http.routers.headscale.rule=Host(`hub.example.com`)
      - traefik.http.routers.headscale.entrypoints=websecure
      - traefik.http.routers.headscale.tls.certresolver=letsencrypt
      - traefik.http.services.headscale.loadbalancer.server.port=8080
    networks: [traefik-public]
networks:
  traefik-public:
    external: true
```
Traefik терминирует TLS и проксирует WebSocket (`Upgrade: tailscale-control-protocol`, метод POST) — это включено «из коробки».

### 4. Запуск и первый узел
```bash
docker compose exec headscale headscale configtest   # до первого старта: создаст ключ noise и БД
docker compose up -d
docker compose exec headscale headscale health
curl -fsS https://hub.example.com/health             # {"status":"pass"} — этот путь отдаётся без авторизации

# пользователь + preauth key (ключ входа узла)
docker compose exec headscale headscale users create alice
docker compose exec headscale headscale preauthkeys create --user 1 --expiration 24h
```
На клиенте:
```bash
tailscale up --login-server https://hub.example.com --authkey <PREAUTH_KEY>
tailscale status
```
Узел получит адрес `100.64.0.x` и имя в MagicDNS (`node.ts.example.com`). Проверка связи: `tailscale ping <peer-ip>`.

**Итог L0:** узлы в разных локациях видят друг друга по стабильным именам и IP.

---

## L1. Базовая эксплуатация: админка, DNS, подсети

### 1. Веб-админка (Headplane)
1. Создайте API-ключ (показывается **один раз**, целиком; в списке — только префикс):
   ```bash
   docker compose exec headscale headscale apikeys create --expiration 8760h
   ```
2. `headplane/config.yaml`: `server.port`, `server.cookie_secure: true` (если всё за HTTPS), `headscale.url: http://headscale:8080`, `headscale.public_url: https://hub.example.com`, `config_path` (монтируйте конфиг headscale read-only).
3. Порт, куда слушает **Headplane**, должен совпадать с портом, который ждёт его healthcheck, и с портом в Traefik-сервисе (`http://headplane:3000`). Три места — одно число.
4. Вход: `https://hub.example.com/admin/login` → API-ключ.
   * Headplane живёт под префиксом `/admin`; если поставить отдельный hostname (`admin.example.com`), настроить Traefik на этот хост + PathPrefix `/admin` (либо отдать редирект `/ → /admin/`).

### 2. Внутренний DNS (MagicDNS + split)
* `dns.magic_dns: true` — имена `*.ts.example.com` резолвятся локально без публичной зоны.
* **Split-DNS**: например, корпоративный домен `example.com` хотим видеть по-разному внутри и снаружи. Укажите AdGuard Home в `dns.nameservers.split`:
  ```yaml
  dns:
    nameservers:
      global: [1.1.1.1, 8.8.8.8]
      split:
        example.com: [100.64.0.1]     # сюда пойдут запросы *.example.com
  ```
  AdGuard Home на том же хосте, привязка строго к `tailscale IP + lo`, порт 53, WAN-53 закрыт. Внутри AdGuard — rewrite-записи (`app.example.com → 100.64.0.20`, `pve1.example.com → 10.10.20.50`).
* **Extra records**: статические A/AAAA прямо в `dns.extra_records` (только A/AAAA) или файлом `dns.extra_records_path` (наблюдается на лету).
* **Приложение на одном IP**: один Traefik на хабе, маршрутизация по Host — все ваши внутренние сервисы получают `https://<name>.example.com` без разных портов.

### 3. Subnet-router (доступ к LAN без клиента на каждом хосте)
На узле-маршрутизаторе (VM/LXC в LAN):
```bash
echo 'net.ipv4.ip_forward = 1' > /etc/sysctl.d/99-tailscale-forward.conf
echo 'net.ipv6.conf.all.forwarding = 1' >> /etc/sysctl.d/99-tailscale-forward.conf
sysctl --system
tailscale up --login-server https://hub.example.com --authkey <KEY> --advertise-routes=10.10.20.0/24
```
На сервере (в контейнере headscale):
```bash
docker compose exec headscale headscale nodes list-routes          # увидеть объявленные
docker compose exec headscale headscale nodes approve-routes -i <ID> -r 10.10.20.0/24
```
> **Грабли:** `--advertise-routes` без `approve-routes` не работает; `approve-routes` без `ip_forward=1` — тоже (пакеты не пересылаются). Проверка: `tracepath` до адреса в LAN с любого узла tailnet.
> Маршрут живёт только пока subnet-router онлайн. **Планируйте путь обхода:** держите в LAN отдельный узел с собственным Tailscale-клиентом (бастион) или второй subnet-router — иначе его падение/миграция отрезает вас от всей подсети.

### 4. Exit-node (весь трафик через точку выхода)
```bash
tailscale up --advertise-exit-node --login-server https://hub.example.com --authkey <KEY>
docker compose exec headscale headscale nodes list-routes --identifier <ID>   # маршрут 0.0.0.0/0 + ::/0
docker compose exec headscale headscale nodes approve-routes -i <ID> -r 0.0.0.0/0,::/0
tailscale set --exit-node=<exit-ip> --exit-node-allow-lan-access
```

### 5. Пользователи, теги, ACL
* `headscale users create`; узлы — либо per-user, либо с тегами (`--tags tag:srv`), теги удобнее для правил доступа.
* `policy.mode: file`, `policy.path: /etc/headscale/acl.hujson` — единый huJSON-файл ACL/Grants (как в Tailscale). По умолчанию политика отсутствует → **разрешено всё**.
* Применение без рестарта: `docker compose kill -s HUP headscale` (или reload сервиса); результат в логе.
* Проверка политики: `headscale policy check -f /etc/headscale/acl.hujson` работает через gRPC к запущенному серверу; на остановленном сервере добавьте `--bypass-grpc-and-access-database-directly` (иначе таймаут/вопрос-подтверждение).

**Итог L1:** управляемый парк узлов, читаемые имена, единые HTTPS-сервисы, доступ к LAN, контролируемый выход в интернет.

---

## L2. Стабильность и автономность

### 1. Embedded DERP + STUN (свой релей и NAT-traversal)
В `config.yaml` (блок `derp.urls` из L0 заменяется этим):
```yaml
derp:
  server:
    enabled: true
    region_id: 999
    region_code: corp
    region_name: "Corporate DERP"
    stun_listen_addr: 0.0.0.0:3478
    verify_clients: true                      # релей только для своих узлов
    private_key_path: /var/lib/headscale/derp_server_private.key
    automatically_add_embedded_derp_region: true
  urls: []                                    # [] = только свой DERP; перечислять tailscale DERP = fallback
  auto_update_enabled: false
```
* В compose **открыть** `3478:3478/udp` наружу; 443 у DERP — тот же Traefik (путь `/derp`, WebSocket upgrade).
* Публичный IP хаба желательно указать явно (`derp.server.ipv4`/`ipv6`), чтобы клиенты анонсировали его в derpmap.
* Проверка:
  ```bash
  tailscale netcheck                       # должен появиться <code> и реальная latency
  curl -s -o /dev/null -w '%{http_code}\n' https://hub.example.com/derp/probe   # 200
  ss -lunp | grep 3478                     # STUN слушает
  ```
* **Решение по `urls`:** оставляя обычные DERP-серверы Tailscale как fallback (`urls: [https://controlplane.tailscale.com/derpmap/default]`, как в базовом L0), вы получаете резерв, если хаб недоступен или релей перегружен. Чистый суверенный вариант (`urls: []`) даёт автономию, но это **single point of failure** (официальная документация предупреждает об этом прямо). Компромисс: хаб + один альтернативный DERP; `auto_update_enabled: false` — фиксированный список, предсказуемость.
* Включение DERP меняет модель отказов: релей несёт не только «сложные» NAT-пары, но и первичный хэндшейк, поэтому 3478/udp и 443 обязаны быть доступны из всех локаций.

### 2. Версии: пиннинг, регламент обновлений
* Путь обновления Headscale — **строго по минорным**: `0.28 → 0.29 → 0.30`, нельзя перескакивать. Всегда читайте CHANGELOG/Release notes: попадаются **BREAKING** (удалённые ключи конфига — сервер просто не стартует, `configtest` это покажет *до* рестарта).
* Порядок: остановить → **бэкап `data/` (БД + ключи)** → обновить образ/бинарник → сверить `config.yaml` с `config-example.yaml` нового тега → `configtest` → старт → `headscale nodes list` (узлы переподключаются сами).
* Клиенты Tailscale автообновляются (там своя политика; stable-канал — чётные минорные версии). На Linux — `unattended-upgrades` + свой источник:
  ```apt
  Unattended-Upgrade::Origins-Pattern {
      "site=pkgs.tailscale.com";
      "origin=Tailscale";
  };
  ```
  (файл `/etc/apt/apt.conf.d/51unattended-upgrades-tailscale`; проверить: `unattended-upgrade --dry-run --debug | grep -i 'allowed origins'`).

### 3. Бэкапы
* Минимум: `config/` (в т.ч. `noise_private.key`, `acl.hujson`) + `data/headscale.db` (+ `derp_server_private.key`). Ключ `noise` — это личность сервера; потеря = все узлы потребуют переподключения.
* SQLite: консистентная копия `sqlite3 headscale.db ".backup '/backup/headscale-$(date +%F).db'"` (или `VACUUM INTO`), а не `cp` на горячую.
* Регулярный шифрованный бэкап + проверка восстановления хотя бы раз на стенде (подняли копию → `headscale health`, список узлов на месте).

### 4. Мониторинг
* `headscale health` (compose healthcheck), `curl https://hub.example.com/health` → 200.
* `/metrics` на `:9090` (Prometheus), отдельно — счётчики DERP (`endpoint="GET /derp"`, `endpoint="GET /derp/latency-check"`) и STUN.
* Логи Traefik/headscale: ошибки сертификатов, 426 на `/derp` (это норма — апгрейд до WebSocket инициирует клиент), 401/403 после смены API-ключей.
* Внешний аптайм-мониторинг `https://hub.example.com/health` + `tailscale netcheck` с нескольких локаций.
* Канарейка: cmd-скрипт `tailscale status --json | jq '...'` на критичных узлах, алерт при `Offline`.

### 5. Антихрупкость DNS
* Локальный `resolv`/hosts-фолбэк на важных хостах для критичных имён (hub, внутренние сервисы) — если MagicDNS/сплит-DNS замолчит, вы не потеряете доступ к админке хаба.
* На хабе — внешний апстрим (1.1.1.1/8.8.8.8) отдельно от внутреннего AdGuard; AdGuard не должен быть единственным DNS для самого хаба.
* `dns.override_local_dns: true` заменяет DNS целиком — убедитесь, что для исключений (гостевые сети, VPN-клиенты) умеете временно отключить (`tailscale set --accept-dns=false`).

**Итог L2:** сеть переживает падение внешних сервисов, обновления и рестарты; инциденты видны раньше пользователей.

---

## L3. Зрелая эксплуатация (что добавляют грамотные инсталляции)

1. **ACL/Grants: default-deny**. Вместо `*  *:*`:
   ```jsonc
   {
     "tagOwners": { "tag:srv": ["alice@"], "tag:router": ["alice@"] },
     "acls": [
       { "action": "accept", "src": ["alice@"], "dst": ["tag:srv:*", "tag:router:*"] },
       { "action": "accept", "src": ["autogroup:member"], "dst": ["tag:srv:443,22","tag:srv:80"] }
     ]
   }
   ```
   Отдельные правила на админ-порты, запрет узлам-клиентам ходить на `22` друг к другу, ограничение subnet-роутера только нужным портам.
2. **Разделение ролей узлов:** `tag:router` (subnet), `tag:srv` (бортовые серверы), `tag:edge` (Traefik), мобильные — под своим пользователем. Никаких «одна общая учётка на всё».
3. **`trusted_proxies`** в `config.yaml` — чтобы в логах был реальный клиентский IP (за Traefik: подсеть docker-бриджа/127.0.0.1). Без него всё выглядит как IP прокси, и аудит/rate-limit невозможны.
4. **Секреты:** API-ключи Headscale — короткий TTL (дни/недели, не годы), ротация по календарю; ключи в секрет-хранилище, не в git; `noise_private.key` и `derp_server_private.key` — с правами 600 и в бэкап.
5. **Firewall на хабе:** наружу 443/tcp, 3478/udp, 80/tcp (ACME) — и всё; 8080/9000/3000 завязаны на внутреннюю Docker-сеть и loopback (не публиковать на `0.0.0.0`). Docker не уважает ufw — публикуйте `127.0.0.1:<port>:<port>` или используйте `iptables-raw`/сетевую политику.
6. **Disaster recovery:** описанный сценарий «хаб сгорел»: новый сервер, тот же `server_url` и DNS, восстановление `config/` + `data/` (включая ключи) → узлы переподключаются без повторного `tailscale up`. Если ключи потеряны — все узлы перевыпускают `--authkey` (preauth key) заново.
7. **Плановые проверки:** раз в квартал — тест восстановления из бэкапа, проверка DERP-пути с мобильной сети (CGNAT), ротация ключей, обзор узлов (`headscale nodes list`; удалить «мёртвые»).

---

## Troubleshooting (быстрая таблица)

| Симптом | Что проверить | Лечение |
|---|---|---|
| Клиент долго «Connecting» / `login-server` недоступен | `curl -sv https://hub.example.com/health`; сертификат; DNS (A-запись не проксируется) | DNS-only A-запись; Let's Encrypt; Traefik router на правильный сервис:8080 |
| 404/502 на `/` или `/admin` | Маршруты Traefik (YAML-провайдер перекрывает docker-labels), PathPrefix, порт сервиса | Синхронизировать порт/путь в трёх местах: config приложения, label/rule, `upstream` |
| `nodes list-routes` пуст / маршрут не появляется | `tailscale up --advertise-routes=...`, затем `approve-routes -i <ID> -r <cidr>` | Утвердить маршрут; проверить, что узел подключён к тому же контроллеру |
| Маршрут утверждён, но LAN недоступна | `sysctl net.ipv4.ip_forward` на subnet-router; `tracepath` до цели; ACL | `ip_forward=1` в `/etc/sysctl.d/`; добавить `accept` в ACL; проверить firewall в LAN |
| `tailscale netcheck` не видит свой DERP | UDP 3478 на роутере/хосте; `stun_listen_addr`; `region_id/code`; `/derp/probe` | Открыть 3478/udp; `ss -lunp | grep 3478`; перезапустить headscale |
| `WRN Partial version match: X/Y endpoints` в Headplane | Версия Headplane vs API Headscale | Предупреждение допустимо (не все эндпоинты); обновить образ UI после обновления сервера |
| API-ключ Headplane отклонён | `apikeys list` — истёк? | `apikeys create --expiration 8760h`, войти новым ключом; удалить истёкшие |
| Сервер не стартует после обновления | `docker compose logs headscale`; `headscale configtest` | Удалить/переименовать поля из BREAKING-списка (напр. `randomize_client_port` в 0.29), повторить |
| MagicDNS не резолвит | `tailscale dns status` на клиенте; `dig @100.64.0.1 <name>`; upstream AdGuard | `split` vs `global`; `override_local_dns`; временно `tailscale set --accept-dns=false` для диагностики |
| Узлы видят друг друга иначе после рестарта хаба | `noise_private.key`/`data/` сохранились? | Восстановить ключи из бэкапа; иначе перевыпустить key для узлов |
| DERP-релей «не работает» | `netcheck` показывает latency; метрики `GET /derp` (426 = норма, 200 = WS-апгрейд) | Включить `verify_clients: false` только для отладки; проверить, что клиенты ходят через Tailscale (не через сторонний VPN, ломающий UDP) |

---

## Безопасность (отдельный раздел)

**Модель угроз.** Control plane (headscale) видит топологию, ключи и выдаёт netmap — его компрометация = контроль над сетью. DERP-релей транзитом несёт зашифрованные пакеты (не может их читать), но видит метаданные и может быть DoS-целью. Subnet-router — точка входа в LAN. Tailscale-клиенты атакуемы как обычное ПО (2026: серия **TS-2026-014..017** «Tailworm» в Tailscale SSH → фикс `1.104.4`; ранее TS-2026-007/009 → `1.98.9`).

**Практика:**

1. **Минимизируй поверхность:** наружу — только 443/tcp, 3478/udp, 80/tcp(ACME). 8080, 9090, 3000 — bind на `127.0.0.1`/docker-сеть. Проверь `ss -ltnup` на хабе (Docker умеет обходить ufw — только bind-адрес реально защищает).
2. **TLS везде:** только HTTPS на 443; HSTS не обязателен, но `cookie_secure: true` для Headplane — да; `config_strict` — да. Не отдавайте Headscale/Headplane по HTTP даже внутри — control-протокол должен идти поверх TLS (иначе MITM/подмена netmap).
3. **Ключи:** API-ключи Headscale — минимальный TTL и ротация; preauth-ключи — одноразовые (`--reusable` только осознанно), с коротким сроком; private keys (`noise_private.key`, DERP) — 0600, в бэкап с шифрованием.
4. **Headplane — это админ-консоль с правом управлять нодами.** Держите её за отдельным путём/поддоменом, не светите в публичном DNS-индексе, ограничьте доступ по IP/ACL; в идеале — docker.sock не монтировать (он даёт root на хосте; если нужен — через read-only socket-proxy только для `headscale`).
5. **ACL — deny-by-default.** «Разрешено всё» (`* → *:*`) годится только на L0. Далее — пользователи/теги, явные разрешения по портам, запрет админ-портов для мобильных, ограничение выхода в LAN только с узлов администраторов. Для критичных сервисов — не выставлять их больше, чем нужно.
6. **Не включай Tailscale SSH (встроенный) без необходимости:** исторически большинство критичных CVE экосистемы — в нём и в web-клиенте. Используйте обычный OpenSSH поверх tailnet с ключами ed25519, ограничьте sshd по интерфейсу/порту ACL.
7. **Версии:** клиенты — **stable-канал** (чётные минорные), автообновление из `pkgs.tailscale.com/stable` (см. L2). Unstable-сборки — не для прод: частые изменения ломают совместимость с Headscale (протокол netmap) и приносят риск remote lockout. Патчи CVE вендор выпускает и в stable; гнаться за unstable не нужно. Сервер Headscale обновляйте **по минорным**, после чтения CHANGELOG и с бэкапом.
8. **Защита от блокировок/компрометации сети:** `verify_clients: true` на DERP (релей только для своих); DERP под отдельным поддоменом; при желании — доступ к DERP только из разрешённых стран через CDN-геоблок (если используете Cloudflare — только как DNS, не как прокси для control-домена).
9. **Логи и аудит:** включить `trusted_proxies` (реальные IP клиентов), журналировать входы в Headplane, событие подключения/отключения узлов; алерт на «новый узел в tailnet» — лучший сигнал компрометации preauth-ключа.
10. **Секреты в конфигах:** `acl.hujson`, `config.yaml` — в приватный репозиторий/секрет-хранилище; в образцы и репозитории — только плейсхолдеры.
11. **Чек-лист при первом развёртывании (security gate):**
    - [ ] A-запись `hub.example.com` — DNS-only (не proxied)
    - [ ] Наружу открыты только 443/tcp, 3478/udp, 80/tcp; 8080/9090/3000 — loopback/docker-only
    - [ ] TLS валиден, `cookie_secure: true`, `config_strict: true`
    - [ ] API-ключи с истечением, preauth-ключи одноразовые
    - [ ] ACL/Grants заданы (не `*`)
    - [ ] `trusted_proxies` настроен
    - [ ] Бэкап `config/` + `data/` проверен восстановлением
    - [ ] Автообновление клиентов включено, образы запинены
    - [ ] `verify_clients: true` для DERP; `netcheck` с мобильной сети показывает DERP

---

## Референсная инсталляция (ориентир по составу)

Схема, проверенная в бою: хаб — публичный VPS с Traefik (entrypoint `websecure`, Let's Encrypt через DNS-01 у DNS-провайдера) → headscale за прокси (порт 8080 только в docker-сети, 3478/udp наружу, образ запинен) → Headplane на `:3000` под префиксом `/admin` (отдельное правило Traefik с приоритетом выше основного роута) → AdGuard Home как split-DNS для корпоративного домена (bind только tailnet-IP и loopback) → subnet-router в виде LXC/VM внутри LAN (адвертит `10.10.20.0/24` с `ip_forward=1`) → узлы: VPS в других локациях, ноутбуки, Windows-хосты, exit-node. Embedded DERP: `region_id 999 / code corp`, `verify_clients: true`, `urls: []`, `auto_update_enabled: false`. Автообновление клиентов на Linux — `unattended-upgrades` с паттернами `site=pkgs.tailscale.com` и `origin=Tailscale`.

**Типовые недочёты, которые стоит закрыть после базового запуска:**
* `trusted_proxies` не задан → в логах headscale только IP прокси;
* `cookie_secure: false` в Headplane при HTTPS-входе → включить;
* ufw на хабе выключен → включить либо подтвердить внешним firewall, что 8080/9090/3000 недоступны;
* ACL «разрешено всё» (`{"action":"accept","src":["*"],"dst":["*:*"]}`) → перейти к deny-by-default с тегами;
* `derp.urls: []` — осознанный single point of failure; минимум — задокументированная процедура восстановления, лучше — fallback-список;
* Headplane смонтирован с `docker.sock` → ограничить доступ к админке (ACL/сеть) либо перейти на socket-proxy.

---

### Быстрый чек-лист «как проверить, что всё сделано правильно»
```bash
# хаб
docker compose exec headscale headscale health
curl -s https://hub.example.com/health -o /dev/null -w 'health=%{http_code}\n'
curl -s -o /dev/null -w 'derp=%{http_code}\n' https://hub.example.com/derp/probe
ss -ltnup | grep -E ':(443|80|3478)\b'
# клиент
tailscale status --json | jq -r '.Self.TailscaleIPs[0]'
tailscale ping <peer>
tailscale netcheck | grep -E 'Nearest DERP|latency' -A3
dig +short @100.100.100.100 <node>.ts.example.com
```
