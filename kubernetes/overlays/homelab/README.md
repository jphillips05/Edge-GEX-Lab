# Homelab overlay

LAN bookmark: `https://gex.jasonphillips.dev`

`.dev` is on the browser HSTS preload list, so Chrome upgrades the host to
HTTPS. The Ingress serves Traefik `web` and `websecure`, with a Let's Encrypt
cert from DNS-01. There is no Cloudflare A record.

This Mac uses public DNS. Add a hosts entry so the name resolves:

```
76.183.178.152 gex.jasonphillips.dev
```

Cluster nodes do not listen on ports 80 or 443. Traefik is NodePort `32184`
and `32284`, and the router forwards hairpin `:80` / `:443` to those
NodePorts. A hosts line that points at `192.168.4.21` fails because that
address has no listener on `:80` or `:443`.

Traefik currently sees every client as `10.42.0.0` (`externalTrafficPolicy:
Cluster`), so a `192.168.4.0/24` `ipAllowList` would 403 LAN browsers too.
The Ingress has no allowlist until Traefik can see real client IPs.

Seal Alpaca secrets from this directory: copy `env.gex.example` to `.env`,
fill it, then `./seal-secrets.sh`. The Cloudflare DNS-01 token lives in
`cloudflare-api-token-sealed.yaml`.
