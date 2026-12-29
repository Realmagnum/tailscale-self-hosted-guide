# CHANGELOG

🌐 [English version](../CHANGELOG.md) · **Русский**

## v1.7.1 (2026-12-29) — Исправления по итогам повторного аудита, SHA-пиннинг CI и обогащение глоссария

- **Ansible и `cloud-init`:** убран дефолтный SSH-lockout (`PermitRootLogin no`) в `ansible-headscale-hub.yml`, drop-in переименован в `00-headscale-hardening.conf` (`first-match-wins`), добавлены `sshd -t`, очистка UFW-правил, `configtest` во временном контейнере и handler `Restart headscale`; добавлены проверки пустого ключа и `trap` в `ansible-tailscale.yml` и `cloud-init-tailscale.yaml`.
- **K8s, Compose и скрипты:** разделены `emptyDir`-тома и заданы `TS_SOCKET`/`TS_STATE_DIR` в `examples/k8s-sidecar/deployment.yaml`; исправлен healthcheck distroless Headplane (`/bin/hp_healthcheck`), добавлен IPv6 `fd7a:115c:a1e0::/48` в Traefik `ipAllowList`, `metrics_listen_addr` привязан к `127.0.0.1:9090`; добавлен staging `mv` на одной ФС в `headscale-backup.sh`, поддержка flow-YAML и `acls` в `headscale-audit.sh`, запрет редиректов в `headscale-node-probe.py`.
- **CI, документация и глоссарий:** все GitHub Actions закреплены по commit SHA, в CI добавлены `caddy validate` и проверка YAML для K8s/Prometheus, синхронизированы `Headscale.md` и `CASE_STUDIES.md`, а [GLOSSARY.md](../GLOSSARY.md) / [ru/GLOSSARY.md](GLOSSARY.md) дополнены 13 DevSecOps-терминами.

## v1.7.0 (2026-12-29) — Комплексный DevSecOps-харденинг (P0 + P1)

- **Периметр, K8s и CI/CD:** исправлен обход `@tailnetOnly` (`path_regexp (?i)^/(admin|webhook)(/|$)` + IPv6 tailnet) в `examples/edge-vps/Caddyfile`; ограничены права K8s RBAC через `resourceNames`, отключён `automountServiceAccountToken` и добавлен Restricted PSS в `examples/k8s-sidecar/deployment.yaml`; устранена инъекция выражений и добавлены минимальные `permissions` в `.github/workflows/*.yml`.
- **Контейнеры, прокси и ACL:** добавлены `no-new-privileges`, `cap_drop: [ALL]`, `read_only: true`, `pids_limit` и `:ro` для конфигов в Compose-шаблонах; добавлены Traefik `ipAllowList` и внутренняя сеть в `hub-traefik-headplane/`; сужены `trusted_proxies` до `/32` и `tag:edge` до `tag:app-n8n`.
- **Provisioning, бэкапы и мониторинг:** стартовый ACL в `ansible-headscale-hub.yml` заменён на `{"grants": []}`, добавлен харденинг `sshd`, удаление открытого правила UFW и права `0700` на `data`/`run`; в `ansible-tailscale.yml` и `cloud-init` внедрён `--authkey=file:/run/tailscale-authkey`; в `headscale-backup.sh` добавлены `umask 077` и атомарный `mv`; добавлены требования SSE-KMS/IAM для Litestream, sandboxing для `systemd`-юнитов, проверка `https://` в `headscale-node-probe.py`, структурный парсинг в `headscale-audit.sh` и синхронизированы guardrails в `skills/*/SKILL.md`.

## v1.6.3 (2026-12-29) — Постквантовая крипто-агильность OpenSSH и правила SSH для AI-агентов

- Добавлен раздел по харденингу OpenSSH и постквантовой крипто-агильности (профили `P0`–`P3`, гибридный PQ KEX, статус ECDSA P-384 / `ssh-mldsa44-ed25519` / `ssh-mldsa87-p384` в upstream, атрибуция CC BY 4.0) в [ADVANCED.md](../ADVANCED.md#34-openssh-hardening--post-quantum-crypto-agility) и [ru/ADVANCED.md](ADVANCED.md#34-харденинг-openssh-и-постквантовая-крипто-агильность), а также обновлены [Headscale.md](../Headscale.md) и [ru/Headscale.md](Headscale.md).
- Добавлены правила безопасности SSH и границ доверия для AI-агентов в [AGENTS.md](../AGENTS.md) и [ru/AGENTS.md](AGENTS.md).
- Добавлены термины по гибридному PQ KEX, гибридным PQ-подписям и крипто-агильности / HNDL в [GLOSSARY.md](../GLOSSARY.md) и [ru/GLOSSARY.md](GLOSSARY.md).
- Добавлена переменная `headscale_ssh_allowed_cidrs` для ограничения SSH management-подсетями в [examples/provisioning/ansible-headscale-hub.yml](../examples/provisioning/ansible-headscale-hub.yml).

## v1.6.2 (2026-12-29) — Ansible-плейбук для хаба, `ansible-lint` в CI и границы автоматизации

- Добавлен провайдер-независимый Ansible-плейбук для развёртывания защищённого хаба Headscale `0.29.9` на Ubuntu/Debian VPS: [examples/provisioning/ansible-headscale-hub.yml](../examples/provisioning/ansible-headscale-hub.yml) (Docker Engine, Caddy на хосте, UFW, `fail2ban`, лимит `systemd-journald`, `unattended-upgrades`, `configtest` и регулярные `age`-бэкапы).
- Добавлена проверка `ansible-lint` для всех плейбуков в `.github/workflows/validate.yml`.
- Обновлены `README.md`, `README_RU.md`, `ADVANCED.md`, `ru/ADVANCED.md` и `examples/README.md`: добавлен полный список `examples/` и явная заметка о границах автоматизации.

## v1.6.1 (2026-12-29) — Ребалансировка Трека 2 и Трека 3

- Перераспределён материал между [Headscale.md](../Headscale.md) (`ru/Headscale.md`) и [ADVANCED.md](../ADVANCED.md) (`ru/ADVANCED.md`) с сохранением полной самодостаточности Треков 1 и 2:
  - В `ADVANCED.md` / `ru/ADVANCED.md` перенесены сценарий Edge VPS, тюнинг `subnet-router` и site-to-site без SNAT, репликация Litestream в S3, устранение SPOF + отдельный `derper` (`derp.yaml`), границы масштабирования, мультитенантность/Ownscale и гайд перехода на `0.30.x`; в `Headscale.md` оставлены короткие ссылки.

## v1.6.0 (2026-12-29) — Подробные профили решений и общий глоссарий

- Дополнены [ALTERNATIVES.md](../ALTERNATIVES.md) и [ru/ALTERNATIVES.md](ALTERNATIVES.md): подробный разбор 7 ключевых решений (`Tailscale + Headscale`, `NetBird`, `Nebula`, `ZeroTier`, `OpenZiti`, `Yggdrasil`, `EasyTier`) по позиционированию, функциям, плюсам и ограничениям.
- Добавлен общий двуязычный глоссарий [GLOSSARY.md](../GLOSSARY.md) и [ru/GLOSSARY.md](GLOSSARY.md) (50+ терминов по архитектуре, обходу NAT, Zero-Trust, стеку Linux и эксплуатации по всем документам).
- Обновлены `README.md`, `README_RU.md`, `Headscale.md`, `ru/Headscale.md`, `mkdocs.yml` и `scripts/validate_repo.py`.

## v1.5.0 (2026-12-29) — Сравнение с open-source альтернативами и кейсы внедрений

- Добавлены [ALTERNATIVES.md](../ALTERNATIVES.md) и [ru/ALTERNATIVES.md](ALTERNATIVES.md):
  - Сравнительная таблица **Tailscale + Headscale** и 9 open-source/self-hosted альтернатив (`NetBird`, `Nebula`, `Netmaker`, `ZeroTier`, `OpenZiti`, `Yggdrasil` / `yggdrasil-go`, `EasyTier`, `tinc`, чистый WireGuard) для дома/homelab и корпоративного продакшена.
  - Разбор архитектурных отличий координированного mesh от бессерверного P2P (`Yggdrasil`, `EasyTier`, `tinc`) и отдельный раздел с реальными кейсами внедрений и ссылками на первоисточники.
- Обновлены `README.md`, `README_RU.md`, `Headscale.md`, `ru/Headscale.md`, `mkdocs.yml` и `scripts/validate_repo.py`.

## v1.4.0 (2026-12-27) — Продвинутый трек (`ADVANCED.md`), живой `policy check` в CI и MkDocs Pages

- **Трек 3 (`ADVANCED.md`, `ru/ADVANCED.md`):** добавлен отдельный продвинутый трек: GitOps `acl.hujson` с `"tests"`, `cloud-init`/`Ansible`/`Terraform`, Kubernetes `containerboot` sidecar/`subnet-router`, Go `tsnet`, точечный egress без `0.0.0.0/0`, проверенные метрики/алерты Prometheus для `0.29.9`, аудит/JIT/границы комплаенса, `NETMAP` для пересекающихся LAN, Active-Standby HA и шардирование на 500–1000+ узлов — при сохранении полной самодостаточности `QUICKSTART.md` и `Headscale.md`.
- **Новые шаблоны в `examples/`:** `examples/gitops-acl/`, `examples/provisioning/`, `examples/k8s-sidecar/` и `examples/observability/`.
- **Усиление CI и сайт документации:** добавлен живой прогон `headscale:0.29.9 policy check` (включая блок `"tests"`) в `.github/workflows/validate.yml`, проверка версий и общих скриптов в `scripts/validate_repo.py`, регулярная E2E-репетиция (`.github/workflows/e2e-rehearsal.yml`), MkDocs Material (`mkdocs.yml` + `.github/workflows/docs.yml`), а `v2.0.0` (`0.30.x`) зафиксирован в бэклоге README.

## v1.3.1 (2026-12-27) — Продакшен-кейсы и типовые сценарии

- Добавлены [CASE_STUDIES.md](../CASE_STUDIES.md) и [ru/CASE_STUDIES.md](CASE_STUDIES.md):
  - 6 реальных продакшен-кейсов (Berry AI 1000+ узлов на Headscale, Instacart в мультиоблаке, роботы Dexory с `4via6`, IoT за 4G/CGNAT в Finter, управляемые exit-node в Mercari и 100–200+ эфемерных CI/CD-раннеров / `tsnet` / Kubernetes Operator) с матрицей переносимости на `Headscale 0.29.x`.
  - 4 готовых сценария эксплуатации для `Headscale 0.29.x` (управляемый egress и IP allowlist, приватный деплой из CI/CD, IoT за 4G/CGNAT + Ansible, мультиоблачный мост).
- Добавлен обзор **Применимость и масштабирование в продакшене** в начало [README.md](../README.md) и [README_RU.md](../README_RU.md), ссылки из `Headscale.md` и проверка паритета EN/RU в `scripts/validate_repo.py`.

## v1.3.0 (2026-12-27) — Технические исправления, `examples/`, операционные скрипты, OIDC/клиенты и CI

- **Технические исправления:**
  - Исправлен `trusted_proxies` для связки Docker bridge + Caddy на хосте (фиксированная подсеть `172.28.0.0/24` + `healthcheck` в `ru/QUICKSTART.md`, `ru/Headscale.md` и `examples/pilot-caddy/`).
  - Исправлен `Origins-Pattern` в `unattended-upgrades` на корректный синтаксис «И» (`"origin=Tailscale,site=pkgs.tailscale.com";`).
  - Добавлена проверка `PRAGMA integrity_check` в `headscale-backup.sh` и явная 5-шаговая инструкция восстановления DR с удалением старых `db.sqlite-wal` и `db.sqlite-shm`.
  - Описана ловушка `not remote_ip 100.64.0.0/10` при открытии `/admin/*` через публичный DNS на Edge VPS.
  - Обновлён `headscale-node-probe.py` (EN/RU): объединение `forced_tags` + `valid_tags` + `tags`, поддержка `PROBE_TAGS`, `WEBHOOK_TOKEN`, `WEBHOOK_FORMAT=json|text` и код возврата `2` при 0 совпавших узлов (`ALLOW_EMPTY=1`).
- **Новые материалы и шаблоны:**
  - Добавлены инструкции подключения Windows, macOS, iOS/Android, эфемерные ключи (`--ephemeral`), минимальный блок `oidc:` для `0.29.9`, заметка про IPv6/NAT64, сервис `headplane` для `compose.yaml` + блок Caddy `/admin*` и таблица быстрой навигации в `Headscale.md` / `ru/Headscale.md`.
  - Добавлены `examples/` (`pilot-caddy/`, `hub-traefik-headplane/`, `edge-vps/`, `backups/`, `systemd/`, `e2e-upgrade-test/`), `headscale-audit.sh` (EN/RU) и unit-тесты в `tests/`.
- **Гигиена репозитория и CI:** добавлены `LICENSE` (MIT), `.gitattributes` (LF), `scripts/validate_repo.py`, GitHub Actions CI (`.github/workflows/validate.yml` с `shellcheck`, тестами и реальным `headscale/headscale:0.29.9 configtest` + `policy check`), а также восстановлена симметрия `README_RU.md`.

## v1.2.2 (2026-12-27) — Сценарий Edge VPS, репликация Litestream в S3, харденинг VPS и E2E-репетиция обновлений

- **Сценарий Edge VPS (`Headscale.md`, `ru/Headscale.md`):** описана публикация выбранных сервисов за CGNAT/NAT через публичный Edge VPS (`tag:edge`), политика `grants` с минимальными правами (`tag:edge → tag:srv` только на прикладные порты, без SSH), Caddy с security-заголовками и фильтром `not remote_ip 100.64.0.0/10` (`/admin/*`, `/webhook/*`), а также обязательный `--accept-dns=false` при совмещении с хабом.
- **Базовый харденинг VPS:** добавлена проверка `authorized_keys` до отключения паролей SSH, `fail2ban` с `bantime.increment = true`, ограничение диска для `systemd-journald` (`SystemMaxUse=500M`, `MaxRetentionSec=1month`) и `ufw allow in on tailscale0`.
- **Litestream в S3 и E2E-репетиция обновлений (`Headscale.md`, `ru/Headscale.md`, `headscale-ops` EN/RU):** добавлена непрерывная репликация SQLite WAL в S3 через Litestream (с отдельным бэкапом `config/` и приватных ключей) и репетиция перехода `0.29.9 → 0.30.x` в тестовом Docker Compose.

## v1.2.1 (2026-12-26) — Мультитенантность/Ownscale, ссылки на проекты и гайд по Linux/LXC subnet-router

- Добавлен обзор мультитенантности (`Users` / ранее `Namespaces` против отдельных инстансов Headscale и [Ownscale](https://ownscale.net/)) в `Headscale.md`, `ru/Headscale.md`, `AGENTS.md` и `ru/AGENTS.md`.
- В `README.md` и `README_RU.md` добавлена таблица **Проекты экосистемы** (ссылки и роли Tailscale, Headscale, Headplane, Ownscale).
- Добавлена пошаговая установка клиента Tailscale на Debian/Ubuntu (`pkgs.tailscale.com` + `install.sh`) и разбор изоляции/граблей Linux/Proxmox LXC/Docker `subnet-router` (`FORWARD DROP`, `ufw`/`firewalld`, `TS_DEBUG_FIREWALL_MODE`, проброс `/dev/net/tun` по `KB1130`, `--accept-routes=false` внутри анонсируемой LAN, `ts-forward`/`ts-input`, `ip_forward=0` в LXC) в `Headscale.md`, `QUICKSTART.md` и `tailscale-ops` (EN и RU).

## v1.2.0 (2026-12-26) — Двуязычный комплект скиллов и усиление эксплуатации

- Добавлены три обезличенных переиспользуемых скилла на английском (`skills/`) и русском (`ru/skills/`): `headscale-deploy`, `headscale-ops` (со справочниками `unattended-upgrades-tailscale.md`, `subnet-router-migration.md` и скриптом `scripts/headscale-node-probe.py`) и `tailscale-ops` (со скриптом `scripts/tailscale-health.sh`).
- Руководство (`Headscale.md`, `ru/Headscale.md`) и скиллы дополнены: скриптом шифрованного бэкапа через `age` с ротацией 14 дней (`sqlite3 .backup` + `config/` + ключи), порогом клиента `v1.80.0` для `Headscale 0.29.6+`, миграцией с Tailscale SaaS (`tailscale logout` + `--reset`), оговоркой по группам OIDC (`v0.33`), строкой `database is locked` в Troubleshooting и пробой живости `headscale-node-probe.py` без Prometheus.
- Обновлены `README.md`, `README_RU.md`, `AGENTS.md` и `ru/AGENTS.md` со ссылками на скиллы и инструкцией подключения.

## v1.1.0 (2026-12-26) — Двуязычная структура EN/RU, `AGENTS.md`, `QUICKSTART.md` и практики эксплуатации

- Репозиторий переведён на симметричную двуязычную структуру: английский — основной в корне (`README.md`, `QUICKSTART.md`, `Headscale.md`, `AGENTS.md`, `CHANGELOG.md`), русский — в `README_RU.md` и `ru/*`.
- Добавлен `ru/AGENTS.md` (`AGENTS.md`) — инструкция для AI-агентов с анкетой сбора вводных, форматом плана, пофазными гейтами и протоколом отката.
- Добавлен `ru/QUICKSTART.md` (`QUICKSTART.md`) — краткий план базового контура из 3 узлов (1 хаб VPS + 1 клиент + 1 subnet-router в офисную LAN).
- Основное руководство `ru/Headscale.md` (`Headscale.md`) дополнено практиками эксплуатации: UDP GRO forwarding (`ethtool` + `systemd`), TCP MSS clamping при PMTUD, `rp_filter=2` и маршрутизация без SNAT, шаблон `derp.yaml` (`900–999`) для standalone `derper`, bootstrapping paradox и пределы масштабирования CPU/netmap.

## v1.0.0 (2026-12-26) — единое переработанное руководство (Headscale 0.29.x + Headplane 0.8.x)

Обе предыдущие версии (`Headscale.md` и `Headscale-v2.md`) объединены в одно непротиворечивое руководство под **Headscale 0.29.9** и **Headplane 0.8.3**; устаревшие `Headscale-v2.md` и `Headscale.pdf` удалены из корня (доступны в истории Git).

Ключевые исправления:
- Устранено противоречие по топологии: разведены два согласованных сценария — раздельный (по официальному FAQ) и проверенный компактный all-in-one на одном VPS с явными ограничениями (`--accept-dns=false`, без `subnet-router`/`exit-node`).
- Закреплено правило трёх доменов (`hs.example.com`, `ts.example.com`, `intra.example.com`), исключающее петли split-DNS и утечку wildcard `*.ts`.
- Дан цельный, готовый для `0.29.9` `config.yaml` (без копирования `config-example.yaml` с демо-IP `198.51.100.1`), с `trusted_proxies`, `override_local_dns: false` и встроенным DERP.
- Исправлены команды и флаги: `docker compose run --rm headscale configtest` до первого запуска, `--advertise-tags` у клиента Tailscale, `--user <USER_ID>` для личных `preauthkeys`, `ip_forward=1` и `autogroup:internet` для `exit-node`, `--accept-routes=true` на Linux.
- Политики переведены с legacy `acls` на актуальный синтаксис `grants`.
- Обновлена конфигурация `Headplane 0.8.3` (убран удалённый `config_strict`, добавлены `base_path`, `base_url`, `cookie_secret`, `data_path`, отключён `docker.sock`).
- Добавлены актуальные практики эксплуатации: отказ от встроенного Tailscale SSH (`TS-2026-009`, `TS-2026-014..017`), предупреждение о Docker vs UFW, канарейка data plane (`tailscale ping --tsmp`), предупреждение о breaking-изменениях `0.30.x`.
- Дополнен раздел диагностики по опыту реальных инцидентов: лестница локализации (`disco → --icmp → ping -4/-6 → порт`), команды `tailscale debug restun` и `force-prefer-derp`, специфика `grants` для тегированных узлов, Windows Firewall, предпочтение IPv6 `AAAA` в Windows и конфликты с соседними оверлеями.
- Проведена изолированная живая верификация конфигов, политик, `/health`, `/derp/probe`, `SIGHUP` и `sqlite3 .backup` на `headscale/headscale:0.29.9` и `tailscale --help`.
- Зафиксирована матрица актуальности версий (`Headscale 0.29.x`, `Tailscale stable`, `Headplane 0.8.x`, `AdGuard Home v0.107.x`), добавлена стратегия обновлений по компонентам и подробный разбор нюансов будущего перехода на `Headscale 0.30.x` (по данным `v0.30.0-beta.1`).

## 2026-12-25 — добавлена вторая, независимая версия

- Добавлена `Headscale-v2.md` (уровни L0 → L3, карта системы, DNS, troubleshooting, безопасность).
- Проверено на `headscale/headscale:0.29.9` в изолированном контейнере.
