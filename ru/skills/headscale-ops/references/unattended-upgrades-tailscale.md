# Автообновление клиентов Tailscale через `unattended-upgrades`

🌐 [English version](../../../../skills/headscale-ops/references/unattended-upgrades-tailscale.md) · **Русский**

## Зачем нужен отдельный паттерн Origins

Официальный apt-репозиторий Tailscale (`https://pkgs.tailscale.com/stable/<distro> <codename> main`) публикует `Release` с `Origin: Tailscale`, `Site: pkgs.tailscale.com` и **пустым полем `Archive`**. Стандартные шаблоны дистрибутивов (`origin=Ubuntu,codename=noble`) никогда не совпадут с пустым `Archive`.

## Конфигурация

Создайте `/etc/apt/apt.conf.d/51unattended-upgrades-tailscale` (`root:root`, `0644`) на каждом apt-хосте (включая LXC `subnet-router`):

```apt
Unattended-Upgrade::Origins-Pattern {
    "origin=Tailscale,site=pkgs.tailscale.com";
};
```

Отдельные строки в `Origins-Pattern` работают как логическое «ИЛИ» (OR), а токены через запятую в одной строке — как «И» (AND).

Убедитесь, что пакет `unattended-upgrades` установлен, а в `/etc/apt/apt.conf.d/20auto-upgrades` включены периодические запуски:

```apt
APT::Periodic::Update-Package-Lists "1";
APT::Periodic::Unattended-Upgrade "1";
```

## Проверка и ловушки

- Проверьте разрешённые источники:
  ```bash
  unattended-upgrade --dry-run --debug 2>&1 | grep -i 'allowed origins'
  ```
  В выводе должны появиться `site=pkgs.tailscale.com, origin=Tailscale`.
- Проверить метаданные репозитория можно системным Python (`/usr/bin/python3`, где установлен `python3-apt`):
  ```bash
  /usr/bin/python3 -c "import apt; c=apt.Cache(); [print(v.version, o.origin, o.site, repr(o.archive)) for v in c['tailscale'].versions for o in v.origins]"
  ```
- На Ubuntu `needrestart` может подвесить удалённый `apt` — задавайте `DEBIAN_FRONTEND=noninteractive NEEDRESTART_MODE=a`.
