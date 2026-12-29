# Быстрый старт: базовый контур Headscale (3 узла)

🌐 [English version](../QUICKSTART.md) · **Русский**

Цель: за 30–60 минут поднять минимальный рабочий контур из трёх узлов — **Хаб VPS** (`hs.example.com`, `203.0.113.10`), **Конечное устройство** (`admin-pc`) и **Офисный subnet-router** (`office-gw`, `tag:router`, LAN `10.42.0.0/24`).

```text
admin-pc (100.64.0.2) ──► WireGuard / DERP ──► office-gw (100.64.0.1, tag:router) ──► LAN 10.42.0.0/24
         ▲                                                  ▲
         └────────────── Control: hs.example.com ───────────┘
                           (VPS 203.0.113.10, вне tailnet)
```

## Предусловия

- **VPS:** Linux со статическим публичным IPv4 и Docker Compose v2.
- **DNS:** `A`-запись `hs.example.com → 203.0.113.10` строго **DNS-only** (без CDN-прокси).
- **Фаервол VPS:** открыты `443/tcp`, `3478/udp`, `80/tcp`; закрыты `8080`, `9090`, `50443`, `53`.
- **Сети:** диапазон `100.64.0.0/10` не пересекается с `10.42.0.0/24` и другими VPN.

---

## Шаг 1. Хаб VPS (`hs.example.com`)

Установите [Caddy](https://caddyserver.com/docs/install) и запишите `/etc/caddy/Caddyfile`:

```caddyfile
http://hs.example.com {
    handle /generate_204 { respond 204 }
    handle * { redir https://{host}{uri} }
}
hs.example.com {
    reverse_proxy 127.0.0.1:8080 {
        header_up True-Client-IP {remote_host}
        header_up X-Real-IP {remote_host}
    }
}
```

Примените `sudo systemctl reload caddy`. Создайте `/opt/headscale/{config,data,run}` с `chmod 700 /opt/headscale/{data,run}` и `/opt/headscale/config/config.yaml`:

```yaml
server_url: https://hs.example.com
listen_addr: 0.0.0.0:8080
metrics_listen_addr: 0.0.0.0:9090
# Трафик с Caddy на хосте в bridge-контейнер приходит с адреса шлюза Docker-сети, а не с 127.0.0.1
trusted_proxies: ["172.28.0.1/32"]
noise: {private_key_path: /var/lib/headscale/noise_private.key}
prefixes: {v4: 100.64.0.0/10, v6: fd7a:115c:a1e0::/48}
database:
  type: sqlite
  sqlite: {path: /var/lib/headscale/db.sqlite, write_ahead_log: true}
policy: {mode: file, path: /etc/headscale/acl.hujson}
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
  urls: []
  auto_update_enabled: false
dns:
  magic_dns: true
  base_domain: ts.example.com
  override_local_dns: false
  nameservers: {global: [], split: {}}
unix_socket: /var/run/headscale/headscale.sock
logtail: {enabled: false}
```

Создайте `/opt/headscale/compose.yaml`:

```yaml
services:
  headscale:
    image: headscale/headscale:0.29.9
    container_name: headscale
    restart: unless-stopped
    command: serve
    ports: ["3478:3478/udp", "127.0.0.1:8080:8080", "127.0.0.1:9090:9090"]
    volumes:
      - ./config:/etc/headscale:ro
      - ./data:/var/lib/headscale
      - ./run:/var/run/headscale
    security_opt: ["no-new-privileges:true"]
    cap_drop: ["ALL"]
    read_only: true
    tmpfs: ["/tmp"]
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

Запустите и проверьте:

```bash
cd /opt/headscale
echo '{"grants":[]}' > config/acl.hujson
docker compose run --rm headscale configtest && docker compose up -d
curl -fsS https://hs.example.com/health
curl -fsS -o /dev/null -w 'derp=%{http_code}\n' https://hs.example.com/derp/probe
hs() { docker compose -f /opt/headscale/compose.yaml exec headscale headscale "$@"; }
```

---

## Шаг 2. Пользователь и политика Grants

```bash
hs users create admin
```

Запишите `/opt/headscale/config/acl.hujson`:

```jsonc
{
  "tagOwners": {"tag:router": ["admin@"]},
  "grants": [
    {"src": ["admin@"], "dst": ["10.42.0.0/24"], "ip": ["tcp:22", "tcp:443"]}
  ]
}
```

Проверьте и примените: `hs policy check -f /etc/headscale/acl.hujson && docker compose -f /opt/headscale/compose.yaml kill -s HUP headscale`.

---

## Шаг 3. Конечное устройство (`admin-pc`)

Установите клиент Tailscale (`stable`) — на Debian/Ubuntu подключите явный apt-репозиторий `pkgs.tailscale.com` (см. [Headscale.md](Headscale.md#4-доступ-подключение-узлов-и-политика-grants)). На `admin-pc`:

```bash
sudo tailscale up --login-server=https://hs.example.com --hostname=admin-pc
```

На хабе подтвердите регистрацию по `AUTH_ID` из ссылки: `hs auth register --auth-id <AUTH_ID> --user admin`. Проверьте `tailscale netcheck` — должен появиться регион `corp`.

---

## Шаг 4. Офисный subnet-router (`office-gw`)

На Linux-шлюзе внутри `10.42.0.0/24` (поднимайте на отдельном минимальном LXC/VM, а не на Docker-хосте с политикой `FORWARD DROP`; в непривилегированном Proxmox LXC пробросьте `/dev/net/tun` по `KB1130` и держите `--accept-routes=false` на самом шлюзе):

```bash
cat <<'EOF' | sudo tee /etc/sysctl.d/99-tailscale-forward.conf
net.ipv4.ip_forward = 1
net.ipv6.conf.all.forwarding = 1
EOF
sudo sysctl --system

NETDEV=$(ip -o route show default | awk '{print $5}' | head -n1)
sudo ethtool -K "$NETDEV" rx-udp-gro-forwarding on rx-gro-list off
```

На хабе выпустите одноразовый ключ: `hs preauthkeys create --tags tag:router --expiration 1h`. На `office-gw`:

```bash
umask 077 && printf '%s' '<PREAUTH_KEY>' | sudo tee /run/tailscale-authkey >/dev/null
sudo tailscale up --login-server=https://hs.example.com --hostname=office-gw --advertise-routes=10.42.0.0/24 --authkey=file:/run/tailscale-authkey
sudo rm -f /run/tailscale-authkey
```

На хабе одобрите маршрут: `hs nodes list-routes`, затем `hs nodes approve-routes --identifier <ID> --routes 10.42.0.0/24`. На Linux-клиенте `admin-pc` включите приём маршрутов: `sudo tailscale set --accept-routes=true`.

---

## Шаг 5. Приёмка (из мобильной сети)

1. `tailscale status` — `admin-pc` и `office-gw` в статусе `active`/`idle`.
2. `tailscale netcheck` — виден регион `corp`.
3. `tailscale ping office-gw.ts.example.com` — есть ответ.
4. Доступ к тестовому серверу в `10.42.0.0/24` по порту `22` или `443` работает.
5. С устройства без VPN или без прав в `acl.hujson` доступ отсутствует.

**Дальше:** для публикации сервисов на `intra.example.com`, split-DNS через AdGuard Home, Headplane, `exit-node`, бэкапов и перехода на `0.30.x` переходите к [полному руководству](Headscale.md).
