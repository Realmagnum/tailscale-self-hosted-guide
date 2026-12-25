# CHANGELOG

## 2026-12-25 — добавлена вторая, независимая версия

* `Headscale-v2.md` — самостоятельное руководство «Self-hosted Tailscale-сеть на Headscale»: уровни зрелости L0 → L3, карта компонентов, DNS (MagicDNS, split, AdGuard), subnet-router/exit-node, embedded DERP, Troubleshooting, безопасность, чек-лист.
* Первая версия (`Headscale.md`, `Headscale.pdf`) не изменялась.
* Проверено на `headscale/headscale:0.29.9` в изолированном контейнере: `configtest`, `serve`, `/health`, `users create`, `preauthkeys create`, `policy check` (online), `nodes list`, `nodes list-routes`, `apikeys create`, старт embedded DERP/STUN.
* Исправление по факту проверки: в минимальный `config.yaml` уровня L0 добавлен `derp.urls` (карта DERP Tailscale Inc.) — без неё 0.29.9 не стартует: `initial DERPMap is empty, Headscale requires at least one entry`. В L2 блок `derp.urls` заменяется на свой embedded DERP.
* Уточнения: `headscale policy check` работает через gRPC к запущенному серверу (офлайн — с `--bypass-grpc-and-access-database-directly`); `headscale configtest` до первого старта создаёт ключ noise и БД; `/health` доступен без авторизации; Headscale и клиент Tailscale на одной ОС официально не поддерживаются (FAQ Headscale).
