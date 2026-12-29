# Сравнение Tailscale + Headscale с open-source self-hosted альтернативами

🌐 [English version](../ALTERNATIVES.md) · **Русский**

Лаконичное сравнение **Tailscale + Headscale** с другими open-source self-hosted виртуальными сетями и P2P-оверлеями — для **домашних стендов (homelab)** и **корпоративного продакшена**, с реальными кейсами внедрений.

---

## 1. Сравнительная таблица: Tailscale + Headscale и open-source альтернативы

| Проект | Лицензия / Язык | Data Plane | Control & Discovery | Обход NAT / Relay | ACL, идентичность и UI | Лучше всего подходит для |
|---|---|---|---|---|---|---|
| [**Tailscale + Headscale**](https://github.com/juanfont/headscale) | `BSD-3-Clause` · Go | WireGuard (L3) | Единый hub (`Headscale`) | STUN + встроенный/отдельный DERP | HuJSON `grants` + OIDC; опционально Headplane UI | Удобный UX на мобильных/ПК, 3–250+ узлов, простой hub |
| [**NetBird**](https://github.com/netbirdio/netbird) | Клиент `BSD-3-Clause`, Сервер `AGPLv3` · Go | WireGuard (L3) | Management + Signal + IdP | WebRTC ICE/STUN/TURN + Relays | Встроенный Web UI, группы OIDC, Device Posture, мультитенант | Команды, которым нужен готовый Web UI, группы OIDC и Posture |
| [**Nebula**](https://github.com/slackhq/nebula) | `MIT` · Go | Noise Protocol (L3) | Децентрализованный CA + stateless Lighthouses | UDP hole-punching + опц. relays | Группы в сертификатах + host-фаервол; без SPOF | Крупные серверные флоты (10k–100k+ хостов) без SPOF |
| [**Netmaker**](https://github.com/gravitl/netmaker) | CE `SSPL` / Pro · Go | Kernel WireGuard (L3) | Центральный сервер + `netclient` | UDP hole-punching + relay | Встроенный UI и ACL (часть enterprise-фич в Pro) | Максимальная скорость kernel WireGuard между облаками/VPC |
| [**ZeroTier**](https://github.com/zerotier/ZeroTierOne) | Ядро `MPL-2.0`, Контроллер `BSL 1.1` · C++ | Свой Salsa20 (**L2 Ethernet + L3 IP**) | Гибрид P2P + Root/Moon серверы (`ztnet` UI) | Сильный UDP hole-punching + roots | Крипто-ID узлов + flow rules; есть broadcast/ARP | L2-мосты, mDNS/LAN-игры, мультиоблачный L2 |
| [**OpenZiti**](https://github.com/openziti/ziti) | `Apache-2.0` · Go | Свой TLS smart routing (**L3 и L7**) | Controller + Edge Routers + SDK | Только исходящие Edge Routers | «Тёмные сервисы» (0 открытых портов), PKI, SDK в коде | Встроенный в приложения Zero Trust и тёмные бастионы |
| [**Yggdrasil (`yggdrasil-go`)**](https://github.com/yggdrasil-network/yggdrasil-go) | `LGPL-3.0` + искл. · Go | E2E-шифрованный **IPv6 (`200::/7`)** | Бессерверный P2P spanning tree | TCP/TLS-пиринг + локальный multicast | Крипто-IP из Ed25519; `AllowedPublicKeys`; alpha/beta | Offline-first сети, распределённые хранилища, IPv6-оверлей |
| [**EasyTier**](https://github.com/EasyTier/EasyTier) | `LGPL-3.0` · Rust | WireGuard / Rust mesh (L3) | Децентрализованный P2P (можно без сервера) | **UDP, TCP, QUIC, WebSocket** | Лёгкий CLI/конфиг, подходит для OpenWrt | Homelab и edge за жёстким CGNAT / блокировкой UDP |
| [**tinc**](https://github.com/gsliepen/tinc) | `GPL-2.0+` · C | OpenSSL/TLS/AES (**L2 или L3**) | Бессерверный full mesh | Прямой P2P + авто-multihop | Ключи по файлам на хост (ручная раздача на масштабе) | Необслуживаемые Linux-связки между ЦОД (25+ лет) |
| **Чистый WireGuard (`wg-quick` / `wg-easy`)** | `GPL-2.0` · Kernel | Kernel WireGuard (L3) | Статические конфиги / простой Web UI | Нет (нужен статический эндпоинт) | Ручные `AllowedIPs` + фаервол хоста | 3–5 статичных VPS с белыми IP |

---

## 2. Выбор под задачу: дом / homelab против корпоративного продакшена

- **Дом, homelab и малые команды (3–50 узлов):**
  - Лучший UX на телефонах/ноутбуках + один лёгкий бинарник хаба → **Tailscale + Headscale**.
  - Готовый Web UI + OIDC + Posture из коробки (но больше контейнеров) → **NetBird**.
  - Без центрального сервера, жёсткий CGNAT/резка UDP, роутеры OpenWrt → **EasyTier** или **Yggdrasil** (только IPv6, локальный multicast).
  - Нужен L2 broadcast, mDNS или LAN-игры → **ZeroTier** (или **tinc** в режиме switch).
  - 3–5 статичных VPS с белыми IP → **Чистый WireGuard**.

- **Корпоративный продакшен (50–100 000+ узлов):**
  - 50–250 узлов, суверенитет данных, простой control plane, зрелые клиенты → **Tailscale + Headscale**.
  - Встроенный Web UI, синхронизация групп OIDC, Device Posture, MSP-управление → **NetBird**.
  - Огромные серверные парки (10k–100k+ хостов), ноль SPOF на control plane, CA-идентичность → **Nebula**.
  - Пиковая пропускная способность kernel WireGuard между VPC → **Netmaker** *(проверяйте лицензию SSPL/Pro)*.
  - «Тёмные сервисы» без открытых портов и L7 Zero Trust в коде → **OpenZiti**.
  - Растягивание L2 между облаками / цехами → **ZeroTier** *(проверяйте коммерческую лицензию BSL 1.1)*.
  - Автономная IPv6-фабрика, переживающая обрыв магистралей → **Yggdrasil** *(строго изолировать через `AllowedPublicKeys`)*.

---

## 3. Архитектурный разрыв: координированный mesh против бессерверного P2P (`Yggdrasil`, `EasyTier`, `tinc`)

1. **Адресация:** Headscale выдаёт `100.64.0.0/10` из центральной БД; **Yggdrasil** вычисляет неизменный IPv6 `200::/7` прямо из публичного ключа Ed25519 (нет IPAM, адрес не меняется при смене провайдера).
2. **Маршрутизация и работа без интернета:** Headscale строит прямой P2P или идёт через DERP; **Yggdrasil** и **tinc** умеют транзитный multi-hop через соседей — Yggdrasil сохраняет связность по локальному Wi-Fi/Ethernet multicast даже при полном падении интернета.
3. **Отзыв доступа и увольнение сотрудников:** в Headscale потерянный ноутбук отключается мгновенно (`hs nodes expire` + OIDC); в чистом P2P приходится обновлять списки ключей (`AllowedPublicKeys` / файлы хостов) на всех узлах.
4. **Риск публичной сети и метаданных:** при подключении **Yggdrasil** к глобальной публичной сети узел начинает ретранслировать чужой зашифрованный трафик и светит метаданные (объём, тайминги). В приватном контуре **обязательно** убирайте публичные bootstrap-пиры и включайте `AllowedPublicKeys`.
5. **Зрелость и мобильная эргономика:** у Tailscale и NetBird зрелые клиенты для iOS/Android/MDM; Yggdrasil (`alpha/beta`), `tinc` и `EasyTier` меняют корпоративную эргономику на автономность и пробитие сложных каналов.

---

## 4. Реальные внедрения и кейсы альтернативных проектов

- **Nebula — Slack (50 000–100 000+ продакшен-хостов):** замена межоблачных IPsec-туннелей на хосты с CA-сертификатами, независимые Lighthouses (без SPOF) и распределённый host-фаервол; выросло в Defined Networking ([Slack Engineering](https://slack.engineering/introducing-nebula-the-open-source-global-overlay-network-from-slack/)).
- **Netmaker — Headout и Elabram:** Headout убрал AWS VPC peering в пользу kernel WireGuard mesh между регионами; Elabram заменил Azure VPN/OpenVPN для финансовых команд с тяжёлыми десктоп-клиентами БД (`Accurate`); APEX Analytix использовал для Kubernetes-mesh ([Netmaker Case Studies](https://www.netmaker.io/case-studies), [Elabram Case Study](https://www.netmaker.io/case-studies/elabram-case-study)).
- **NetBird — MSP-мультитенантность и распределённый AI:** self-hosted связки Management + Signal + Relay на PostgreSQL + OIDC (Keycloak/Authentik/Entra ID) + HA routing peers + CrowdSec ([NetBird MSP](https://netbird.io/use-cases/msp), [Multi-Cloud AI](https://docs.netbird.io/use-cases/cloud/distributed-multi-cloud-ai)).
- **ZeroTier — Мультиоблако и промышленный IoT на L2:** объединение AWS/GCP/Azure и заводских цехов как единого виртуального L2-коммутатора с сегментацией под PCI-DSS/HIPAA ([ZeroTier Multi-Cloud](https://www.zerotier.com/blog/tame-multi-cloud-chaos-with-mesh-networking/)).
- **OpenZiti — «Тёмные бастионы» и гибридный M2M (Azure OpenAI ↔ On-Prem):** полный отказ от открытых портов на jump-хостах и защита трафика через встроенные SDK и корпоративный PKI ([OpenZiti Azure OpenAI](https://blog.openziti.io/securing-azure-openai-applications-with-openziti)).
- **Yggdrasil (`yggdrasil-go`) — Распределённый S3 (`Garage`), OpenWrt-сети и научные тесты:**
  - Пиринг кластеров распределённого объектного хранилища (*Garage* S3) между провайдерами поверх стабильных крипто-адресов `200::/7` ([JunkMesh Architecture](https://junkmesh.com/architecture/network/)).
  - Сообщества на OpenWrt, EdgeRouter и VyOS с автообнаружением по локальному multicast (`MulticastInterfaces`).
  - Академические симуляции (`Meshnet-Lab` / `CEUR-WS`), показавшие превосходство компактной маршрутизации Yggdrasil над OLSR/Babel при росте хопов и отказе магистральных провайдеров ([CEUR-WS Paper](https://ceur-ws.org/Vol-3790/paper10.pdf)).
- **EasyTier — Мульти-провайдерный homelab и edge за жёстким CGNAT:** объединение домашней оптики, OpenWrt-роутеров и VPS (Nomad/Consul/TiKV) без центрального сервера с фоллбэком UDP/TCP/QUIC/WebSocket ([EasyTier Write-up](https://www.codemoomoo.dev/blog/EasyTier.md)).
- **tinc — Меж-ЦОД оверлеи на Linux:** проверенные временем прямые P2P-туннели с автоматическим multi-hop отказоустойчивым маршрутом без центрального хаба, дополняющие комьюнити-сети наряду с Freifunk/B.A.T.M.A.N.-adv.
