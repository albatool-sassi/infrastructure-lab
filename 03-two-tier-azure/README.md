# Stage 3: Two-tier build

This is the main stage. I added a private backend, gave it a way out to the internet without letting anything in, put a reverse proxy in front of it, locked it down with a second NSG, and then broke the rules on purpose to see what that looks like.

The scenario is an internal status page. The web server shows its own status, and asks a small API on the backend for the rest.

> **Add architecture diagram here** (made in Stage 9): `vm-web-01` in `snet-web`, `vm-backend-01` in `snet-backend`, `natgw-lab`, Bastion Developer, `nsg-web` and `nsg-backend`.

## Design

| Piece | Detail |
|---|---|
| `vm-web-01` | `snet-web`, 10.0.1.4, public IP, nginx |
| `vm-backend-01` | `snet-backend`, 10.0.2.4, no public IP, Flask API on port 5000 |
| `natgw-lab` | NAT gateway on `snet-backend`, gives the backend outbound access only |
| Bastion Developer | How I log in to the backend, from the portal |
| `nsg-web` | SSH from my IP, HTTP on port 80 from the internet |
| `nsg-backend` | The three rules below |

Traffic goes: browser to nginx on `vm-web-01`, then `/api/` is proxied to `http://10.0.2.4:5000` on `vm-backend-01`. Nothing on the internet can start a connection to the backend.

![vm-backend-01 overview, in vnet-lab/snet-backend with no public IP](screenshots/S12-backend-overview.png)

*`vm-backend-01` overview, in `vnet-lab/snet-backend` with no public IP.*

## Getting the backend out to the internet

The backend has no public IP, and a VM in that position has no route to the internet by default. It needs one to install packages. I tested it before changing anything: `curl` to the Ubuntu archive timed out.

![ip addr showing 10.0.2.4, then the timed-out curl](screenshots/S13-no-outbound.png)

*`ip addr` showing 10.0.2.4, then the timed-out `curl`.*

I created a NAT gateway, `natgw-lab`, with its own public IP, and attached it to `snet-backend` only. After that the same `curl` returned `HTTP/1.1 200 OK`. A NAT gateway only handles connections that start from the inside, so the backend can fetch updates and nothing outside can reach it through that address.

![the same curl now returning 200](screenshots/S14-outbound-via-nat.png)

*The same `curl` now returning 200.*

![natgw-lab networking page with snet-backend selected](screenshots/S15-natgw-subnet.png)

*`natgw-lab` networking page with `snet-backend` selected.*

## The backend API

A small Flask app with two routes, `/health` and `/api/status`. The second returns the host name, uptime, one-minute load and disk usage as JSON. It runs under gunicorn with two workers, managed by systemd as `statusapi.service`.

A few choices I made, and why:

- A dedicated account. The service runs as `statusapi`, which exists only for this. If the app were compromised it would have no access beyond its own files.
- Locked-down files. `app.py` is owned by `root:statusapi` with mode 640, so the service can read it but not change it.
- `NoNewPrivileges=true` and `PrivateTmp=true` in the unit file, which cost nothing and remove two easy escalation routes.
- `Restart=on-failure` with `RestartSec=3`, so it comes back by itself if it dies.

I tested the restart by killing the main process with `kill -9`. The journal shows `Failed with result 'signal'`, then a scheduled restart job, then a new process three seconds after the kill, matching `RestartSec`. The process ID changed from 2931 to 3009.

![systemctl status statusapi, the listener on port 5000, the processes running as statusapi, and a local curl of /api/status](screenshots/S16-api-running.png)

*`systemctl status statusapi`, the listener on port 5000, the processes running as `statusapi`, and a local `curl` of `/api/status`.*

![the kill -9, the changed process ID and the journal entries for the restart](screenshots/S17-api-selfheal.png)

*The `kill -9`, the changed process ID and the journal entries for the restart.*

## The reverse proxy

On the web server, nginx serves the page and proxies `/api/` to the backend. I set short timeouts on purpose, 3 seconds to connect and 5 to read. If the backend stops answering, the page should show an error quickly instead of hanging.

```
# the important lines of the proxy block
location /api/ {
    proxy_pass http://10.0.2.4:5000;
    proxy_connect_timeout 3s;
    proxy_read_timeout 5s;
}
```

I ran `nginx -t` before reloading, as I learned in Stage 2. Then I checked the three layers one at a time from the web server: the backend directly on `10.0.2.4:5000/health`, the config test, and `localhost/api/status` through the proxy.

The page refreshes every 5 seconds from `/api/status`. To check the data was live and not cached, I compared the uptime counter in two screenshots taken 52 seconds apart. It moved by 52 seconds.

![the three checks from the web server](screenshots/S18-proxy.png)

*The three checks from the web server.*

![the status page with live backend data](screenshots/S19-status-page.png)

*The status page with live backend data.*

## Locking down the backend

At this point the backend accepted anything from inside the network, because of Azure's built-in `AllowVnetInBound` rule. I wanted it to accept only what the page needs. I made `nsg-backend` with three rules and attached it to `snet-backend` once the rules existed, so there was no gap.

| Priority | Name | Port | Source | Action |
|---|---|---|---|---|
| 100 | `Allow-API-From-Web` | TCP 5000 | 10.0.1.0/24 | Allow |
| 110 | `Allow-SSH-From-Bastion` | TCP 22 | 168.63.129.16 | Allow |
| 4096 | `Deny-All-Inbound` | Any | Any | Deny |

The deny rule matters. The built-in `AllowVnetInBound` rule at 65000 would otherwise let anything inside the network through. A deny at 4096 is checked first, so it overrides it.

The source `168.63.129.16` looks odd. It is a platform address that Microsoft uses, and Bastion Developer connects from it. The usual advice to allow the Bastion subnet does not apply here, because Developer has no subnet of its own.

![nsg-backend inbound rules with 100, 110 and 4096 above the defaults](screenshots/S20-nsg-backend.png)

*`nsg-backend` inbound rules with 100, 110 and 4096 above the defaults.*

Then I tested it from the web server:

- `curl` to port 5000 still works.
- `nc` to port 5000 succeeds.
- `nc` to port 22 times out. SSH is running on the backend, and the NSG is silently dropping it.

![the three tests from the web server](screenshots/S21-nsg-tests.png)

*The three tests from the web server.*

Bastion still connected to `vm-backend-01` afterwards, which proves the rule for 168.63.129.16 works in practice.

## The fault: a rule in the wrong order

NSG rules run from the lowest number to the highest, and the first match wins. The usual mistake is a deny with a lower number than the allow it should sit behind. I made it on purpose.

I first tried to put the deny at priority 90 and the portal refused, because custom rules only accept 100 to 4096. So I moved `Allow-API-From-Web` down to 300 and added `Deny-API-Test` at 200, which blocks TCP 5000 from 10.0.1.0/24. The deny now has the lower number, so it is checked first.

**Symptoms.** On the web server, `curl` to `/api/status` returned `HTTP/1.1 504 Gateway Time-out`, which arrived after nginx's 3 second connect timeout. A direct `curl` to the backend timed out after 5 seconds.

The error code already says something. A 502 or "connection refused" means the packet reached the backend and nothing was listening, which is a service problem. A 504 or a timeout means no answer ever came back, which points at the network.

![the 504 and the timed-out curl](screenshots/S22-fault-symptoms.png)

*The 504 and the timed-out `curl`.*

**Diagnosis.** First I checked whether the backend itself was healthy. On `vm-backend-01` through Bastion, the service was `active`, it was listening on port 5000, and a local `curl` returned `{"status":"ok"}`. The process IDs were the same as after the restart test, so nothing had changed on the machine. The fault was between the two servers.

![the backend checks from the Bastion terminal](screenshots/S23-backend-healthy.png)

*The backend checks from the Bastion terminal.*

Then I asked Azure which rule was responsible, using IP flow verify in Network Watcher, for TCP from 10.0.1.4 to port 5000 on `vm-backend-01`. It answered **Access denied** and named `Deny-API-Test` in `nsg-backend`.

![IP flow verify result naming Deny-API-Test in nsg-backend](screenshots/S24-culprit.png)

*IP flow verify result naming `Deny-API-Test` in `nsg-backend`.*

**Fix.** I set `Allow-API-From-Web` back to priority 100, so it is checked first, and then deleted `Deny-API-Test`. The page came back. The rule set was back to 100, 110 and 4096.

![the status page live again](screenshots/S25-fixed.png)

*The status page live again.*

## What I would change

- TLS. The web NSG allows port 80 only and the page is served over plain HTTP. I did not set up certificates. For anything real I would add TLS at nginx and redirect HTTP to HTTPS.
- One backend VM. If it fails, the API is down. The proxy timeouts make that visible quickly, but there is no failover.
- Port 5000 from the whole web subnet. It is the right size for one web VM, but I would narrow it to specific addresses or use application security groups if more VMs joined that subnet.

## Files

- `files/index.html`: the status page
- `files/app.py`: the API
- `files/statusapi.service`: the systemd unit
- `files/nginx-statuspage.conf`: the nginx site with the proxy
- `screenshots/`: the images above
