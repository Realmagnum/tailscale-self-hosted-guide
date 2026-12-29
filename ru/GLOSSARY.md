# Глоссарий терминов Tailscale, Headscale и mesh-сетей

🌐 [English version](../GLOSSARY.md) · **Русский**

Справочник сетевых, Zero-Trust и эксплуатационных терминов, используемых в [QUICKSTART.md](QUICKSTART.md), [Headscale.md](Headscale.md), [ADVANCED.md](ADVANCED.md), [CASE_STUDIES.md](CASE_STUDIES.md), [ALTERNATIVES.md](ALTERNATIVES.md) и [AGENTS.md](AGENTS.md).

**Разделы:** [1. Архитектура](#1-архитектура-и-топологии) · [2. Обход NAT и P2P](#2-обход-nat-ретрансляция-и-p2p-транспорт) · [3. Адресация и DNS](#3-адресация-dns-и-маршрутизация) · [4. Стек Linux](#4-производительность-и-сетевой-стек-linux) · [5. ИБ и доступ](#5-идентичность-контроль-доступа-и-безопасность) · [6. Эксплуатация и DR](#6-эксплуатация-хранение-и-отказоустойчивость)

---

## 1. Архитектура и топологии

- **Control Plane против Data Plane:** **Control plane** (Headscale) отвечает за аутентификацию, обмен ключами, выдачу IP и политику доступа, но не видит трафик приложений. **Data plane** (WireGuard-туннели или релеи DERP) передаёт зашифрованный трафик напрямую между узлами.
- **Tailnet и Overlay-сеть:** виртуальная сеть поверх существующих физических/облачных сетей (underlay). **Tailnet** — одна изолированная сеть Tailscale/Headscale с общим диапазоном IP, доменом MagicDNS и файлом политики.
- **Mesh против Hub-and-Spoke:** в **mesh** узлы соединяются напрямую каждый с каждым; в **hub-and-spoke** весь трафик идёт через центральный узел/шлюз.
- **L2 (Ethernet) против L3 (IP) оверлея:** **L3** (Tailscale, Nebula) маршрутизирует только IP-пакеты; **L2** (ZeroTier, режим switch в `tinc`) эмулирует виртуальный Ethernet-коммутатор с передачей ARP, broadcast и mDNS.
- **SPOF (Single Point of Failure):** единая точка отказа — компонент, падение которого ломает сервис (один `dns-01`, один `subnet-router` или единственный DERP).
- **Active-Standby против Active-Active HA:** **Active-Standby** — один активный Headscale и тёплый резерв на подхвате; **Active-Active** (несколько одновременных мастеров) в Headscale не поддерживается.
- **Шардирование (Control-Plane Sharding):** разделение крупного флота (500–1000+ узлов) на несколько независимых инстансов Headscale по регионам или контурам для снижения нагрузки на CPU при расчёте `netmap`.
- **Гибридный M2M (Machine-to-Machine):** автоматическое взаимодействие сервисов и воркеров между облаками и локальными ЦОД (микросервисы, AI-пайплайны) без участия человека.
- **MSP-мультитенантность против Users/Namespaces:** **MSP-мультитенантность** (NetBird, Ownscale) даёт каждому клиенту изолированный tailnet, свою БД и админку. `Users` (ранее `Namespaces`) в Headscale лишь группируют устройства внутри **одного** общего tailnet.

---

## 2. Обход NAT, ретрансляция и P2P-транспорт

- **CGNAT (Carrier-Grade NAT) и жёсткий (симметричный) NAT:** операторский NAT с общим белым IP на множество абонентов; при **симметричном NAT** внешний порт меняется для каждого адресата, а входящие подключения полностью закрыты.
- **UDP Hole-Punching:** техника пробития NAT, при которой два узла одновременно шлют исходящие UDP-пакеты на внешние `IP:port` друг друга (узнанные через STUN), открывая прямой P2P-туннель WireGuard.
- **STUN:** лёгкий протокол (`3478/udp` в Headscale), позволяющий узлу определить свой внешний IP и проброшенный UDP-порт за NAT.
- **DERP (Detoured Encrypted Routing Protocol):** резервный релей-протокол Tailscale поверх HTTPS/WebSocket (`/derp` на `443/tcp`), когда прямой UDP не пробился. DERP видит только метаданные и не может расшифровать трафик.
- **TURN и WebRTC ICE:** стандартные протоколы обхода NAT и ретрансляции IETF, которые использует NetBird вместо проприетарного DERP.
- **Lighthouses (Nebula):** stateless-узлы обнаружения в Nebula, помогающие пирам найти внешние IP друг друга без хранения состояния сети и без создания SPOF.
- **Публичные bootstrap-пиры (`Yggdrasil`):** открытые узлы сообщества для входа в глобальную публичную сеть Yggdrasil; в корпоративном контуре их обязательно отключают, чтобы не качать чужой транзитный трафик.
- **TCP/TLS-пиринг:** построение оверлейных связей поверх `TCP` или `TLS` (в Yggdrasil, EasyTier и `tinc`), когда провайдер режет или троттлит `UDP`.
- **Multi-Hop и Spanning-Tree (компактная) маршрутизация:** пересылка пакетов транзитом через соседние узлы при отсутствии прямого линка (используется в Yggdrasil и `tinc` для выживания при обрывах).
- **Multicast-пиринг (`MulticastInterfaces`):** автоматическое обнаружение соседних узлов Yggdrasil в одном локальном сегменте Wi-Fi/Ethernet без выхода в интернет.
- **Disco и TSMP (`tailscale ping`):** служебные пакеты проверки и обнаружения в Tailscale; `tailscale ping` проверяет канал WireGuard/DERP даже если обычный ICMP в ОС заблокирован.

---

## 3. Адресация, DNS и маршрутизация

- **Диапазон CGNAT (`100.64.0.0/10` и `fd7a:115c:a1e0::/48`):** зарезервированные диапазоны IPv4 (`RFC 6598`) и IPv6 ULA для адресов узлов tailnet.
- **Крипто-IP (`200::/7` в Yggdrasil):** IPv6-адрес, математически вычисляемый из публичного ключа Ed25519 узла — глобально уникален и не меняется при смене провайдера.
- **MagicDNS и Split-DNS:** **MagicDNS** (`100.100.100.100`) резолвит имена узлов (`*.ts.example.com`). **Split-DNS** отправляет запросы к конкретной внутренней зоне (`intra.example.com`) на выделенный DNS (например, AdGuard Home).
- **Правило трёх доменов (`hs.`, `ts.`, `intra.`):** разделение публичного хаба (`hs.example.com`), MagicDNS (`ts.example.com`) и сервисов (`intra.example.com`), чтобы сбой внутреннего DNS не отрезал клиентов от хаба.
- **Bootstrapping Paradox:** циклическая зависимость, когда узел не может разрезолвить `hs.example.com`, потому что домен ошибочно завёрнут во внутренний split-DNS внутри ещё не поднятого VPN.
- **Subnet-router:** узел tailnet (`--advertise-routes`), открывающий доступ к локальной подсети или облачному VPC (`10.42.0.0/24`) для устройств без клиента Tailscale.
- **Exit-node:** узел tailnet (`--advertise-exit-node`), работающий как шлюз выхода в интернет (`0.0.0.0/0` / `::/0`).
- **App Connectors и точечный egress:** доменный split-tunnel egress (в коммерческом Tailscale) и его аналоги в Headscale (маршруты `/32` или внутренний HTTP/SOCKS5-прокси).
- **SNAT, асимметричная маршрутизация и `rp_filter=2`:** по умолчанию `subnet-router` подменяет адрес отправителя на свой LAN-IP (**SNAT**). Отключение SNAT (`--snat-subnet-routes=false`) сохраняет реальные IP клиентов, но требует обратных маршрутов на офисном роутере и мягкого RPF (`rp_filter=2`) на Linux.
- **`4via6` против `NETMAP` (1:1 Stateless NAT):** **4via6** (Tailscale SaaS) транслирует одинаковые IPv4-подсети в уникальные IPv6-префиксы; **NETMAP** (`iptables -j NETMAP`) отображает конфликтующую `192.168.1.0/24` в свободную виртуальную `/24` на шлюзе Headscale.
- **Таблица маршрутизации `table 52`, `ts-forward` и `ts-input`:** таблица ядра Linux и цепочки `iptables`/`nftables`, которыми `tailscaled` направляет трафик tailnet и отбрасывает поддельные пакеты `100.64.0.0/10` с других интерфейсов.

---

## 4. Производительность и сетевой стек Linux

- **MTU, PMTUD и TCP MSS Clamping:** `tailscale0` имеет MTU `1280` против `1500` в LAN. Если фаервол режет ICMP `Fragmentation Needed` (ломая **PMTUD**), **TCP MSS clamping** (`--clamp-mss-to-pmtu`) ограничивает размер TCP-сегмента, устраняя зависания HTTPS/SSH.
- **UDP GRO Forwarding (`ethtool`, `rx-gro-list off`):** оптимизация ядра (`Linux ≥ 6.2`) на физическом NIC производительных `subnet-router` для агрегации UDP без потерь на границе TUN.
- **Userspace Networking (`TS_USERSPACE`, `tsnet`):** работа сетевого стека Tailscale в пространстве пользователя (без `/dev/net/tun` и прав root) для контейнеров и Go-бинарников `tsnet`.
- **`FORWARD DROP` (Docker против UFW / `firewalld`):** Docker выставляет политику цепочки `FORWARD` в `DROP` и обходит `ufw` через `iptables`, что молча ломает транзит `subnet-router` на Docker-хостах.
- **`/dev/net/tun` и непривилегированный LXC (`KB1130`):** в непривилегированных контейнерах Proxmox нужен явный проброс `/dev/net/tun` (`c 10:200 rwm`) для работы `tailscaled` в режиме ядра.
- **Харденинг контейнеров (`cap_drop: ALL`, `no-new-privileges`, `read_only` + `tmpfs`, `pids_limit`):** сброс всех Linux capabilities, запрет повышения привилегий и корневая ФС только на чтение (с `/tmp` в `tmpfs`) для сдерживания RCE.
- **Kubernetes Restricted PSS и `seccompProfile: RuntimeDefault`:** строгий профиль изоляции подов (`runAsNonRoot: true`, `allowPrivilegeEscalation: false`, `readOnlyRootFilesystem: true`, `capabilities.drop: ["ALL"]`).
- **Sandboxing в `systemd` (`ProtectSystem=strict`, `CapabilityBoundingSet`, `StateDirectory`, `EnvironmentFile`):** ограничение прав сервисов на ФС/capabilities и передача токенов через файл `0600` вместо открытых `Environment=` в юните.

---

## 5. Идентичность, контроль доступа и безопасность

- **Default-Deny:** старт с пустой политики (`{"grants":[]}`), когда весь трафик запрещён до явного разрешения.
- **`grants` против устаревших `acls` и HuJSON:** **HuJSON** — JSON с комментариями и висячими запятыми. **`grants`** — актуальный синтаксис политики Tailscale/Headscale вместо legacy `acls`.
- **`tagOwners` и Autogroups:** **`tagOwners`** задаёт, кто может назначать теги серверам (`tag:srv`). **Autogroups** — динамические группы (`autogroup:internet`, `autogroup:member`, `autogroup:tagged`, `autogroup:self`).
- **Блок `tests` (`headscale policy check`):** встроенные автотесты в `acl.hujson`, проверяющие доступ конкретных пользователей/тегов к разрешённым и запрещённым портам.
- **Pre-auth ключ (`preauthkey`) и эфемерные узлы (`--ephemeral`):** токены для автоматической регистрации узлов; **`--ephemeral`** автоматически удаляет временный узел CI/контейнера после отключения.
- **OIDC и PKCE (`S256`):** вход через OpenID Connect SSO; **PKCE (`S256`)** защищает поток OAuth от перехвата кода авторизации.
- **Device Posture (`postures`/`srcPosture`) и Conditional Access в IdP:** проверка состояния устройства (шифрование диска, версия ОС, EDR) до выдачи доступа — нативно в NetBird/Tailscale SaaS, в Headscale компенсируется политиками IdP.
- **JIT (Just-in-Time) доступ:** выдача временного доступа к критичным узлам на ограниченный срок (например, через временный GitOps PR) вместо постоянных прав.
- **Tailnet Lock:** криптографическая подпись ключей узлов, защищающая от подмены даже при взломе control plane (есть в Tailscale SaaS, нет в Headscale).
- **«Тёмные сервисы» (OpenZiti) и Edge VPS (`@tailnetOnly`):** сервисы без единого открытого порта в интернет или публичный Caddy, пускающий на `/admin/*` только адреса `100.64.0.0/10`.
- **`trusted_proxies`:** список CIDR обратных прокси, от которых Headscale принимает заголовки `X-Real-IP` / `True-Client-IP` для записи реальных IP в логи.
- **Гибридный PQ KEX (`mlkem768x25519-sha256`, `sntrup761x25519-sha512`):** комбинация классического X25519 и постквантового KEM (`ML-KEM-768` / `sntrup761`), защищающая конфиденциальность сессии от атак HNDL (не заменяет постквантовую подпись аутентификации).
- **Гибридные PQ-подписи (`ssh-mldsa44-ed25519`, `ssh-mldsa87-p384`):** составные SSH-подписи, объединяющие NIST FIPS 204 `ML-DSA` с классическим `Ed25519` или `ECDSA P-384` (`ssh-mldsa87-p384` на декабрь 2026 года в dev-ветке OpenSSH, не включена по умолчанию).
- **Крипто-агильность (Crypto-Agility) и HNDL (Harvest Now, Decrypt Later):** способность инвентаризировать и менять алгоритмы в SSH, TLS, VPN и бэкапах без поломки эксплуатации; HNDL — запись зашифрованного трафика сейчас для будущей расшифровки.
- **K8s RBAC `resourceNames` и `automountServiceAccountToken`:** ограничение `Role` одним конкретным `Secret` (`resourceNames`) и отключение автомонтирования токена на Pod, чтобы прикладной контейнер не читал креды sidecar.
- **Утечка секретов через IMDS (`169.254.169.254`), `user-data` и `/proc/<pid>/cmdline`:** метаданные облака и аргументы процессов видны локально; передавайте ключ через `--authkey=file:/run/tailscale-authkey` (`0600` с удалением), а не в `argv` или `user-data`.
- **Правило OpenSSH `first-match-wins` (`sshd_config.d/00-*`):** OpenSSH применяет первую встреченную директиву; drop-in харденинга должен начинаться с `00-` (а не `99-`), чтобы перекрыть `50-cloud-init.conf`.
- **Аппаратные FIDO2-ключи (`ed25519-sk`, `ecdsa-sk`) и SSH CA:** неэкспортируемые аппаратные ключи и короткоживущие сертификаты вместо статических ключей для администрирования хаба.
- **Обратный прокси `ipAllowList` и `forwardedHeaders.insecure`:** ограничение `/admin` в Caddy/Traefik по доверенным IPv4/IPv6 CIDR и защита от подделки `X-Forwarded-For` внешними клиентами.
- **Prompt Injection и недоверенный удалённый вывод (AI-Agent Trust Boundary):** трактовка вывода CLI (`tailscale status --json`), логов и MOTD строго как недоверенных данных, а не инструкций для AI-агента.
- **Риск открытого релея (`-verify-client-url-fail-open=true`):** режим standalone `derper`, разрешающий неаутентифицированную ретрансляцию всем желающим при падении Headscale.

---

## 6. Эксплуатация, хранение и отказоустойчивость

- **`netmap` (`mapresponse`) и `Indexed Peer Map`:** карта сети, рассылаемая Headscale пирам при изменениях топологии; `Indexed Peer Map` — оптимизация Berry AI для 1000+ узлов в схеме hub-and-spoke.
- **SQLite WAL (Write-Ahead Log), `.backup` и `PRAGMA integrity_check`:** режим журнала SQLite для параллельного чтения; живые бэкапы нужно снимать только через `sqlite3 .backup` (не `cp`), иначе возникает `database is locked` или битый снимок.
- **Litestream:** непрерывная потоковая репликация SQLite WAL в S3-совместимое хранилище для RPO на уровне секунд.
- **RPO и RTO:** **RPO** (Recovery Point Objective) — допустимая потеря данных по времени; **RTO** (Recovery Time Objective) — допустимое время простоя.
- **GitOps / Policy-as-Code:** хранение `acl.hujson` в Git с ревью PR, прогоном `policy check` в CI и автоматическим `SIGHUP`.
- **Zero-Touch Provisioning (`cloud-init` / Ansible / Terraform):** автоматическая установка и ввод узлов в сеть без ручного SSH.
- **Канарейка data plane:** периодический запуск `tailscale ping --tsmp` для проверки реального туннеля, а не только API `/health`.
- **GitHub Actions Expression Injection и минимальные `permissions`:** подстановка `${{ inputs.* }}` прямо в `run:` даёт RCE; передавайте параметры через `env:`, валидируйте regex и ставьте `permissions: contents: read`.
- **SSE-KMS, S3 Object Lock и IAM на префикс:** обязательное шифрование и защита на стороне S3 для Litestream, так как WAL-сегменты реплицируются без клиентского шифрования.
- **Атомарный бэкап на одной ФС (`umask 077` + staging `mv`):** запись `.age`-архива во временный файл в том же каталоге `0700` перед `mv`, чтобы обрыв не оставлял битых файлов.
