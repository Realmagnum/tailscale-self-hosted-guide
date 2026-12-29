# Продакшен-кейсы и типовые сценарии эксплуатации

🌐 [English version](../CASE_STUDIES.md) · **Русский**

Сети на базе Tailscale и self-hosted Headscale работают одинаково предсказуемо и на домашнем полигоне из 3 узлов, и в мультиоблачных командах или парках из 1000+ edge-устройств. В этом документе собраны **реальные продакшен-кейсы** (с разбором применимости и потолков масштабирования) и **готовые сценарии** для `Headscale 0.29.x`.

---

## 1. Реальные продакшен-кейсы

### 1.1 Berry AI — 1000+ Edge-узлов компьютерного зрения на self-hosted Headscale
- **Первоисточник:** [Optimizing Headscale for 1,000+ Nodes with an Indexed Peer Map](https://engineering.berry-ai.com/optimizing-headscale-for-1-000-nodes-with-an-indexed-peer-map-2d99608294f9)
- **Задача:** подключить больше тысячи промышленных мини-ПК с Vision AI, стоящих рядом с камерами на объектах заказчиков (за чужими фаерволами и NAT), к центральным серверам обработки и мониторинга.
- **Архитектура:** self-hosted **Headscale** в топологии *hub-and-spoke* — edge-коробки общаются только с центральными хабами, но не друг с другом.
- **Ключевой вывод:** на 1000+ узлах штатный пересчёт `netmap` сложностью $O(n^2)$ (сравнение каждого узла с каждым при любом изменении состояния) упёрся в CPU. Команда Berry AI пропатчила `hscontrol/policy/v2/`, добавив **Indexed Peer Map** — построение карты только для пар `edge ↔ хаб` (на 1010 узлах время расчёта `netmap` упало со `113 ms` до `718 µs`, а аллокации памяти — со `157.7 MiB` до `1.6 MiB`).
- **Применимость в Headscale:** прямое подтверждение работы Headscale на большом флоте и точная граница (~250–1000+ узлов), после которой нужно шардирование или доработка `netmap`.

### 1.2 Instacart — замена 8 корпоративных VPN в мультиоблаке (AWS + GCP)
- **Первоисточник:** [How Instacart reduces developer disruptions](https://tailscale.com/customers/instacart)
- **Задача:** за 10 лет роста накопилось 8 отдельных легаси-VPN под разные сегменты AWS и GCP. Инженеры теряли до 20 минут в день на переключение профилей и повторную MFA, а поддержка разбирала ~10 VPN-тикетов в неделю.
- **Архитектура:** единый tailnet поверх AWS, GCP и ноутбуков разработчиков: **subnet-router** (для управляемых БД вроде RDS), **exit-node**, **split-DNS** и жёсткие **ACL** (включая изоляцию контуров под требования HIPAA).
- **Результат:** тикеты по VPN упали почти до нуля, онбординг нового разработчика в сеть сократился до <1 минуты.
- **Применимость в Headscale:** полностью воспроизводится на `Headscale 0.29.x` (OIDC + `subnet-router` + `exit-node` + split-DNS + `grants`).

### 1.3 Dexory — ~200 автономных складских роботов с одинаковыми локальными подсетями
- **Первоисточник:** [How Dexory secures a global fleet of inventory robots with Tailscale](https://tailscale.com/customers/dexory)
- **Задача:** парк из ~200 роботов инвентаризации (LiDAR + 3D-камеры, до 36 ТБ данных в сутки) на складах заказчиков с нестабильным Wi-Fi. Внутри каждого робота использовалась **одна и та же приватная подсеть `10.x.x.x`** для камер и датчиков.
- **Архитектура:** на бортовом ПК каждого робота агент Tailscale работает как **4via6 subnet router**, транслируя одинаковые IPv4-сети роботов в уникальные IPv6-префиксы внутри tailnet. Инженеры получают временный доступ по ACL для снятия логов и видеопотока.
- **Применимость в Headscale:** паттерн бортового `subnet-router` + ACL работает и на Headscale, но **4via6** для конфликтующих подсетей — преимущество коммерческого Tailscale (в Headscale проще закладывать уникальные CIDR на этапе сборки).

### 1.4 Finter (Норвегия) — AI-камеры платных дорог поверх 4G/CGNAT
- **Первоисточник:** [Finter Customer Story](https://tailscale.com/customers/finter)
- **Задача:** управлять растущим флотом дорожных AI-камер (старт с 80 узлов → рост в 2–3 раза) через сотовые 4G-модемы (CGNAT, динамические IP, обрывы связи) силами команды ~20 человек.
- **Архитектура:** *hub-and-spoke* + центральная управляющая VM с **Ansible**, которая по mesh-сети накатывает прошивки и снимает диагностику без покупки статических белых IP у операторов.
- **Применимость в Headscale:** 100% воспроизводится на `Headscale 0.29.x` + региональные `derper` и одноразовые `preauthkeys`.

### 1.5 Mercari — 2000+ сотрудников и мобильное QA через Exit Nodes в GCP
- **Первоисточник:** [How Mercari improved accessibility, security, and made VPNs simple](https://tailscale.com/customers/mercari)
- **Задача:** более 2000 сотрудников в Японии и США страдали от обрывов старого VPN, особенно QA-инженеры мобильных приложений. Для доступа к тестовым стендам и платёжным/банковским API требовался выход строго с корпоративных IP (IP allowlist).
- **Архитектура:** **Okta** SSO + пул **exit-node на VM в Google Cloud** со статическими внешними IP, управляемый через теги и ACL.
- **Применимость в Headscale:** 100% воспроизводится на `Headscale 0.29.x` (OIDC + `tag:exit` + `autogroup:internet` в `grants`).

### 1.6 Эфемерные CI/CD-раннеры (100–200+ на Headscale) и сервисы без бастионов (`tsnet` / K8s)
- **CI/CD на Headscale:** в публичных отчётах ([r/selfhosted](https://www.reddit.com/r/selfhosted/comments/1ns79kt/headscale_is_amazing/)) на одном Headscale держат 100–200+ одновременных `--ephemeral` раннеров GitHub Actions (подключение <4 с, жёсткие ACL на `tag:ci`, автоудаление после джобы).
- **Паттерны экосистемы Tailscale:**
  - **[`tsnet`](https://tailscale.com/docs/features/tsnet):** Go-приложения встраивают узел tailnet прямо в бинарник (`srv.ListenTLS()`), получая имя MagicDNS и TLS-сертификат без системного демона и бастионов.
  - **[Kubernetes Operator](https://tailscale.com/docs/kubernetes-operator):** проксирует `kube-apiserver` с маппингом групп Tailscale в заголовки `Impersonate-Group`, убирая API кластера из публичного интернета.

### Матрица переносимости: Headscale `0.29.x` против Tailscale SaaS

| Возможность / кейс | Self-hosted `Headscale 0.29.x` | Tailscale SaaS |
|---|---|---|
| Мультиоблачный `subnet-router` + split-DNS + `exit-node` (Instacart, Mercari) | Работает из коробки | Работает из коробки |
| IoT за 4G/CGNAT + Ansible hub-and-spoke (Finter) | Работает из коробки | Работает из коробки |
| 100–200+ эфемерных CI/CD-раннеров (`--ephemeral`) | Работает из коробки | Работает из коробки |
| Пересекающиеся LAN роботов/площадок (`4via6`) (Dexory) | Используйте уникальные CIDR | Нативный `4via6` |
| K8s `kube-apiserver` `Impersonate-Group` и `tsnet` | Частично / кастомно | Нативный Operator + `tsnet` |
| 1000+ меняющихся узлов на одном control plane (Berry AI) | Шардирование или патч `netmap` | Управляемое масштабирование |
| Синхронизация групп OIDC в ACL/grants | В планах (`v0.33`); `groups` в `acl.hujson` | Нативно |

---

## 2. Типовые рабочие сценарии для Headscale 0.29.x

### Сценарий A — Управляемый egress и статический IP allowlist (паттерн Mercari)

Выпускайте трафик QA, финансов или интеграций к партнёрским API через выделенный `exit-node` VPS с белым IP, оставляя остальной трафик команды на прямом интернете.

```text
Ноутбук QA (group:qa-egress) ──► exit-vps (tag:exit, 203.0.113.50) ──► API партнёра / банка (IP Allowlist)
```

1. На `exit-vps` включите `ip_forward=1` (см. [Headscale.md](Headscale.md#6-филиалы-subnet-router-и-точка-выхода-exit-node)) и выполните `sudo tailscale set --advertise-exit-node`.
2. На хабе одобрите маршрут: `hs nodes approve-routes --identifier <ID> --routes 0.0.0.0/0` *(в `0.30.x` нужно одобрять оба маршрута `0.0.0.0/0` и `::/0`; при маршрутизации IPv6 настройте маскарадинг IPv6)*.
3. В `acl.hujson` разрешите `autogroup:internet` только нужной группе:
   ```jsonc
   {
     "tagOwners": {"tag:exit": ["infra@"]},
     "groups": {"group:qa-egress": ["qa@"]},
     "grants": [
       {"src": ["group:qa-egress"], "dst": ["autogroup:internet"], "ip": ["*"]}
     ]
   }
   ```
4. На устройстве QA: `sudo tailscale set --exit-node=203.0.113.50 --exit-node-allow-lan-access`.

### Сценарий B — Приватный деплой из CI/CD с эфемерными раннерами

Деплой из GitHub Actions или GitLab CI на внутренние серверы без открытия SSH (`22/tcp`) и админок в интернет.

1. В `acl.hujson` ограничьте `tag:ci` строго до целевого порта деплоя:
   ```jsonc
   {
     "tagOwners": {"tag:ci": ["infra@"], "tag:deploy-target": ["infra@"]},
     "grants": [
       {"src": ["tag:ci"], "dst": ["tag:deploy-target"], "ip": ["tcp:22"]}
     ]
   }
   ```
2. Выпустите короткоживущий эфемерный ключ (`hs preauthkeys create --ephemeral --tags tag:ci --expiration 1h`) и передайте его через защищённый секрет окружения (`TS_AUTHKEY`):
   ```yaml
   - name: Connect to private tailnet
     env:
       TS_AUTHKEY: ${{ secrets.TS_AUTHKEY }}
       TS_HOST: ci-${{ github.run_id }}
     run: |
       . /etc/os-release
       curl -fsSL "https://pkgs.tailscale.com/stable/${ID}/${VERSION_CODENAME}.noarmor.gpg" | sudo tee /usr/share/keyrings/tailscale-archive-keyring.gpg >/dev/null
       printf 'deb [signed-by=/usr/share/keyrings/tailscale-archive-keyring.gpg] https://pkgs.tailscale.com/stable/%s %s main\n' "${ID}" "${VERSION_CODENAME}" | sudo tee /etc/apt/sources.list.d/tailscale.list >/dev/null
       sudo apt-get update && sudo apt-get install -y tailscale
       trap 'sudo rm -f /run/tailscale-authkey' EXIT
       umask 077 && printf '%s' "$TS_AUTHKEY" | sudo tee /run/tailscale-authkey >/dev/null
       sudo tailscale up --login-server=https://hs.example.com --authkey=file:/run/tailscale-authkey --hostname="$TS_HOST"
   - name: Deploy over tailnet
     run: |
       printf '%s\n' "${{ secrets.DEPLOY_KNOWN_HOSTS }}" > ~/.ssh/known_hosts
       ssh -o StrictHostKeyChecking=yes deploy@100.64.0.20 "systemctl reload app"
   - name: Disconnect ephemeral node
     if: always()
     run: sudo tailscale logout || true
   ```
3. **Ограничение:** никогда не передавайте многоразовые `preauthkeys` в ненадёжные pull-request workflow; ограничивайте секрет защищёнными ветками и окружениями.

### Сценарий C — IoT / Edge-флот за 4G/CGNAT + Ansible (паттерн Finter / Berry AI)

Управление полевыми устройствами за сотовым CGNAT без возможности горизонтального перемещения между узлами.

```text
Ansible Hub (tag:ops-hub) ──tcp:22──► Edge IoT (tag:edge-iot, 4G/CGNAT) ──tcp:443──► Ingest-сервер (tag:ingest)
                                          ✕ (нет доступа edge-to-edge)
```

1. Жёстко закрепите hub-and-spoke в `acl.hujson` (не добавляйте правило `tag:edge-iot` → `tag:edge-iot`):
   ```jsonc
   {
     "tagOwners": {
       "tag:ops-hub": ["infra@"],
       "tag:edge-iot": ["infra@"],
       "tag:ingest": ["infra@"]
     },
     "grants": [
       {"src": ["tag:ops-hub"], "dst": ["tag:edge-iot"], "ip": ["tcp:22"]},
       {"src": ["tag:edge-iot"], "dst": ["tag:ingest"], "ip": ["tcp:443"]}
     ]
   }
   ```
2. Поднимите региональные `derper` (`derp.yaml`, регионы `900–999`) ближе к сотовым операторам и назначайте непересекающиеся локальные CIDR, если часть узлов работает как `subnet-router`.
3. **Порог масштабирования:** следите за CPU хаба на пересчётах `netmap`; при росте выше ~250–500 часто меняющихся узлов или приближении к 1000 узлам разносите флот по отдельным инстансам Headscale.

### Сценарий D — Мультиоблачный мост к управляемым сервисам (паттерн Instacart)

Объединение приватных VPC в AWS/GCP и управляемых БД (например, RDS) без установки клиента на сами БД и без настройки VPC peering:

- Разверните **HA-пару `subnet-router`** (`tag:router`, с `--accept-routes=false` на обоих шлюзах) внутри каждого облачного VPC с анонсом приватного CIDR (`10.20.0.0/16`).
- Свяжите со split-DNS (`intra.example.com`), чтобы разработчики открывали `db.intra.example.com` напрямую с ноутбуков.
- Детали настройки `subnet-router`, `ethtool` UDP GRO и HA-переключения: [Headscale.md §6](Headscale.md#6-филиалы-subnet-router-и-точка-выхода-exit-node).
