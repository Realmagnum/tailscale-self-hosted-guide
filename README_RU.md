# Self-Hosted Tailscale на базе Headscale

[![Languages: EN | RU](https://img.shields.io/badge/Languages-English_%7C_%D0%A0%D1%83%D1%81%D1%81%D0%BA%D0%B8%D0%B9-blue.svg)](README.md)
[![Headscale: 0.29.x](https://img.shields.io/badge/Headscale-0.29.9-green.svg)](ru/Headscale.md)
[![Headplane: 0.8.x](https://img.shields.io/badge/Headplane-0.8.3-green.svg)](ru/Headscale.md)
[![Tailscale: stable](https://img.shields.io/badge/Tailscale-stable-blue.svg)](ru/Headscale.md)
[![CI](https://github.com/Realmagnum/tailscale-self-hosted-guide/actions/workflows/validate.yml/badge.svg)](https://github.com/Realmagnum/tailscale-self-hosted-guide/actions/workflows/validate.yml)
[![License: MIT](https://img.shields.io/badge/License-MIT-yellow.svg)](LICENSE)

🌐 [English version](README.md) · **Русский**

Практическое руководство по развёртыванию и эксплуатации частной сети **Headscale + Tailscale** для объединения офисов, серверов и удалённых рабочих станций: внутренние HTTPS-сервисы на собственном поддомене, встроенный или распределённый DERP, маршрутизация филиалов, безопасность, диагностика и автоматизация через AI-агентов.

## Применимость и масштабирование в продакшене

Та же архитектура масштабируется от домашнего полигона из 3 узлов до мультиоблачных команд и парков из 1000+ edge-устройств:

| Кейс | Масштаб | Решённая задача | Архитектурный паттерн |
|---|---|---|---|
| [**Berry AI**](https://engineering.berry-ai.com/optimizing-headscale-for-1-000-nodes-with-an-indexed-peer-map-2d99608294f9) | 1000+ Edge Vision AI | Доступ к узлам за чужим NAT | Self-hosted **Headscale** hub-and-spoke + `Indexed Peer Map` |
| [**Instacart**](https://tailscale.com/customers/instacart) | Мультиоблако (AWS + GCP) | Замена 8 легаси-VPN; тикеты почти в ноль | `subnet-router` (RDS/VPC), `exit-node`, split-DNS, HIPAA ACL |
| [**Dexory**](https://tailscale.com/customers/dexory) | ~200 складских роботов | Одинаковые подсети `10.x.x.x` на роботах | `4via6` subnet routing + временный доступ по ACL |
| [**Finter**](https://tailscale.com/customers/finter) | 80 → 200+ AI-камер | Управление флотом поверх 4G/CGNAT | Hub-and-spoke + центральная VM с **Ansible** |
| [**Mercari**](https://tailscale.com/customers/mercari) | 2000+ сотрудников и QA | Белый IP allowlist для партнёрских/банковских API | **Okta** SSO + пул `exit-node` в GCP |
| [**CI/CD**](https://www.reddit.com/r/selfhosted/comments/1ns79kt/headscale_is_amazing/) и [`tsnet`](https://tailscale.com/docs/features/tsnet) / [K8s](https://tailscale.com/docs/kubernetes-operator) | 100–200+ раннеров | Приватный деплой без публичного SSH/API | `--ephemeral` раннеры `tag:ci`; `tsnet` / K8s Operator |

Подробный разбор кейсов и готовые сценарии для `Headscale 0.29.x` (управляемый egress, эфемерный CI/CD, IoT за 4G/CGNAT + Ansible, мультиоблачный мост) — в [ru/CASE_STUDIES.md](ru/CASE_STUDIES.md).

## Документы

Три самодостаточных трека по нарастанию сложности: **Трек 1 (Быстрый старт)** → **Трек 2 (Базовый прод)** → **Трек 3 (Продвинутый)**, а также **Кейсы** и **Инструкция для AI-агентов**.

| Документ | Назначение |
|---|---|
| [ru/QUICKSTART.md](ru/QUICKSTART.md) | **Трек 1** — краткий план базового контура (30–60 мин): 1 хаб VPS + 1 клиент + 1 subnet-router в офисную LAN |
| [ru/Headscale.md](ru/Headscale.md) | **Трек 2** — самодостаточное основное руководство: DNS, OIDC, филиалы, Headplane, ИБ, `age`-бэкапы и Troubleshooting |
| [ru/ADVANCED.md](ru/ADVANCED.md) | **Трек 3** — Edge VPS, site-to-site без SNAT, GitOps/`tests`, IaC, K8s/`tsnet`, Prometheus/аудит, Litestream/HA, мультитенантность, масштаб 1000+ и `0.30.x` |
| [ru/CASE_STUDIES.md](ru/CASE_STUDIES.md) | Реальные продакшен-кейсы (1000+ узлов) и типовые сценарии для `Headscale 0.29.x` |
| [ru/ALTERNATIVES.md](ru/ALTERNATIVES.md) | Сравнение с open-source альтернативами (`NetBird`, `Nebula`, `ZeroTier`, `OpenZiti`, `Yggdrasil`, `EasyTier`, `tinc`) и кейсы внедрений |
| [ru/GLOSSARY.md](ru/GLOSSARY.md) | Общий глоссарий терминов Tailscale, Headscale, обхода NAT, Zero-Trust и mesh-сетей |
| [ru/AGENTS.md](ru/AGENTS.md) | Инструкция для AI-агентов: анкета сбора вводных, формат плана, пофазное развёртывание и откат |
| [ru/CHANGELOG.md](ru/CHANGELOG.md) | История изменений |

## Проекты экосистемы

| Проект | Ссылки | Для чего нужен |
|---|---|---|
| **Tailscale** | [tailscale.com](https://tailscale.com/) · [GitHub](https://github.com/tailscale/tailscale) | Mesh VPN-клиент на базе WireGuard для серверов, ноутбуков и смартфонов; поднимает прямые P2P-туннели и пробивает NAT. |
| **Headscale** | [headscale.net](https://headscale.net/) · [GitHub](https://github.com/juanfont/headscale) | Open-source self-hosted control plane вместо облачного сервера координации Tailscale Inc. для одного `tailnet` (ключи, `netmap`, MagicDNS, `grants`, встроенный DERP). |
| **Headplane** | [headplane.net](https://headplane.net/) · [GitHub](https://github.com/tale/headplane) | Опциональный веб-интерфейс поверх API Headscale для просмотра узлов, одобрения маршрутов и управления ключами. |
| **Ownscale** | [ownscale.net](https://ownscale.net/) · [GitHub](https://github.com/gabriel-vasile/ownscale) | Open-source мультитенантный сервер координации и веб-консоль поверх Headscale для запуска нескольких изолированных организаций (`tailnet`) на одном сервере (`BSD-3-Clause`, ранняя ветка `v0.1.x`). |

## Скиллы для AI-агентов (`ru/skills/`)

Переиспользуемые обезличенные скиллы для AI-агентов (скопируйте или сделайте симлинк `ru/skills/*` в `~/.agents/skills/`, `~/.config/opencode/skills/` или `~/.hermes/skills/`):

| Скилл | Назначение |
|---|---|
| [ru/skills/headscale-deploy](ru/skills/headscale-deploy/SKILL.md) | Развёртывание новой сети с нуля: анкета Фазы 0, пилот и эскалация |
| [ru/skills/headscale-ops](ru/skills/headscale-ops/SKILL.md) | Валидация (`0.29.9`), обновления, DERP/Headplane, `unattended-upgrades`, перенос `subnet-router`, [headscale-audit.sh](ru/skills/headscale-ops/scripts/headscale-audit.sh) и [headscale-node-probe.py](ru/skills/headscale-ops/scripts/headscale-node-probe.py) |
| [ru/skills/tailscale-ops](ru/skills/tailscale-ops/SKILL.md) | Диагностика через CLI, 4-слойная локализация, `serve`/`funnel` и [tailscale-health.sh](ru/skills/tailscale-ops/scripts/tailscale-health.sh) |

## Шаблоны (`examples/`)

Готовые конфиги и скрипты в [examples/](examples/README.md): `pilot-caddy/`, `hub-traefik-headplane/`, `edge-vps/`, `backups/` (`age` + Litestream), `systemd/` (`tailscale-ethtool.service`, `tailnet-canary.sh`), `e2e-upgrade-test/`, `gitops-acl/`, `provisioning/` (`cloud-init`, клиентский `ansible-tailscale.yml` и хаб `ansible-headscale-hub.yml`), `k8s-sidecar/` и `observability/`.

- **Границы автоматизации:** репозиторий поставляет провайдер-независимые шаблоны (Docker Compose, Caddy/Traefik, `systemd`, `cloud-init` и Ansible для хаба и клиентов на Ubuntu/Debian). Облачные Terraform-модули (AWS/GCP/Hetzner) намеренно вынесены за рамки проекта, чтобы не привязываться к конкретному провайдеру; для декларативного управления ресурсами Headscale используйте community-провайдер `headscale` (см. [ru/ADVANCED.md](ru/ADVANCED.md)).

## Структура репозитория

```text
tailscale-self-hosted-guide/
├── LICENSE            # Лицензия MIT
├── README.md          # Английская версия (основная)
├── README_RU.md       # Русская версия
├── QUICKSTART.md      # Базовый контур из 3 узлов (EN)
├── Headscale.md       # Полное руководство (EN)
├── AGENTS.md          # Инструкция для AI-агентов (EN)
├── ADVANCED.md        # Трек 3: DevOps, K8s, наблюдаемость и масштаб (EN)
├── ALTERNATIVES.md    # Сравнение с open-source альтернативами (EN)
├── CASE_STUDIES.md    # Продакшен-кейсы и сценарии (EN)
├── GLOSSARY.md        # Глоссарий терминов (EN)
├── CHANGELOG.md       # История изменений (EN)
├── examples/          # Готовые шаблоны compose, Caddy, бэкапов, systemd и E2E
├── skills/            # Скиллы для AI-агентов (EN)
├── scripts/           # Скрипты валидации репозитория
├── tests/             # Unit-тесты операционных скриптов
└── ru/
    ├── QUICKSTART.md  # Базовый контур из 3 узлов (RU)
    ├── Headscale.md   # Полное руководство (RU)
    ├── AGENTS.md      # Инструкция для AI-агентов (RU)
    ├── ADVANCED.md    # Трек 3: DevOps, K8s, наблюдаемость и масштаб (RU)
    ├── ALTERNATIVES.md # Сравнение с open-source альтернативами (RU)
    ├── CASE_STUDIES.md # Продакшен-кейсы и сценарии (RU)
    ├── GLOSSARY.md    # Глоссарий терминов (RU)
    ├── CHANGELOG.md   # История изменений (RU)
    └── skills/        # Скиллы для AI-агентов (RU)
```

## Целевые версии

- **Headscale:** `0.29.x` (проверено на `0.29.9`; нюансы перехода на `0.30.x` разобраны отдельно)
- **Клиенты Tailscale:** `stable` (`≥ 1.104.4`; порог протокола `v1.80.0` для Headscale `0.29.6+`)
- **Обратный прокси:** `Caddy` или `Traefik`
- **Опционально:** `Headplane 0.8.3`, `AdGuard Home v0.107.79`

## Дорожная карта и бэклог

- **`v2.0.0` (Бэклог — трек стабильного `Headscale 0.30.x`):** после выхода стабильного `0.30.x` и совместимого `Headplane` зафиксировать ветку `0.29.x` тегом `v1.x` (LTS) и перевести `main` на `0.30.x` (`check all`, `debug health`, `/api/v2`, OAuth-клиенты, совместимость с Kubernetes Operator и проверенный через E2E-стенд маршрут обновления).

> Все домены, IP-адреса и подсети в примерах условные (`example.com`, `203.0.113.10`, `10.42.0.0/24`). Перед вводом в эксплуатацию замените их на свои значения и проверьте на пилотных узлах.
