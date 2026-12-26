# CHANGELOG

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
