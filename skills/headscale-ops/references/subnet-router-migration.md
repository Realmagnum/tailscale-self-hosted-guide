# Safely Migrating a Subnet Router Between Hypervisor Nodes

🌐 **English** · [Русская версия](../../../ru/skills/headscale-ops/references/subnet-router-migration.md)

When your admin workstation reaches a management LAN (`10.42.0.0/24`) through a `subnet-router` (`subnet-gw`, `100.64.0.11`), stopping or migrating that gateway cuts your own SSH session mid-operation.

## 1. Confirm the Dependency

```bash
ip route get 10.42.0.50     # dev tailscale0, table 52
tracepath -n 10.42.0.50     # hop 1 = 100.64.0.11
```

## 2. Establish a Second Access Path BEFORE Stopping Anything

Use another in-LAN host that runs its own Tailscale client (`bastion-01`, e.g., `100.64.0.9`) as a `ProxyJump` bastion. Verify SSH to both hypervisors (`node-a`, `node-b`) **before** touching `subnet-gw`:

```bash
ssh -o ProxyJump=bastion-01 -p 2225 root@node-a hostname
ssh -o ProxyJump=bastion-01 -p 2225 root@node-b hostname
```

## 3. Run Migration & Monitor via Bastion

- Expect the direct migration SSH call to hang/time out when `subnet-gw` stops — the cluster task continues in the background. Do not blindly retry.
- Check task status and logs **from `bastion-01`** until completion.

## 4. Post-Migration Verification

```bash
# Via bastion-01 on node-b:
pct exec <CTID> -- tailscale status
pct exec <CTID> -- sysctl net.ipv4.ip_forward   # must be 1

# From admin workstation:
tracepath -n 10.42.0.50   # still hop 1 = 100.64.0.11
tailscale ping 100.64.0.11
```
