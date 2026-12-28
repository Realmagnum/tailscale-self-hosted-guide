# GitOps ACL Policy Validation

`acl.hujson` includes a `"tests"` block verified by `headscale policy check` (`Headscale 0.29.9`).

## CI Validation Snippet

```yaml
- name: Validate acl.hujson
  run: |
    docker compose -f /opt/headscale/compose.yaml exec -T headscale \
      headscale policy check -f /etc/headscale/acl.hujson
```

Reload on merge without restarting Headscale:

```bash
docker compose -f /opt/headscale/compose.yaml kill -s HUP headscale
```
