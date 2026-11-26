# Stage 2: Linux operations on the web server

The goal here was to run the web server the way I would look after it in a job: a managed service, sensible users and permissions, a script that checks it regularly, and a record of what happened when I broke it.

## What I built on `vm-web-01`

| Piece | How it is set up |
|---|---|
| nginx | Installed from the Ubuntu repository, enabled under systemd so it starts at boot |
| Users | `deploy` and `auditor`, both ordinary users |
| Group | `webadmins`, which `deploy` belongs to |
| Web directory | `/var/www/html`, owned by `root:webadmins`, mode 2775 |
| Health check | `/usr/local/bin/healthcheck.sh`, run every minute by cron |
| Check log | `/var/log/healthcheck.log` |

The page itself is `index.html`, which in Stage 3 turns into the status page.

### Service

```
systemctl is-active nginx     # active
systemctl is-enabled nginx    # enabled
```

`curl -I http://localhost` returns `HTTP/1.1 200 OK` from `nginx/1.24.0`, and `ss -tlnp` shows nginx listening on port 80 for IPv4 and IPv6. From my laptop, the public IP serves the page.

![is-active, is-enabled, the 200 response and the listening port](screenshots/S4-nginx-active.png)

*`is-active`, `is-enabled`, the 200 response and the listening port.*

![the page open in a browser](screenshots/S5-status-page.png)

*The page open in a browser.*

### Users and permissions

The web directory is `drwxrwsr-x root webadmins`. The `s` in the group part is the setgid bit. It means files created in the directory inherit the group `webadmins`, so anyone in that group can edit what another member created. Without it, each new file would belong to its creator's own group.

I tested it from both sides:

- `deploy` can create a file in `/var/www/html`, and the file comes out as `deploy:webadmins`.
- `auditor` cannot. `touch` fails with `Permission denied`, because it is not in `webadmins` and the directory is not writable by others.
- `sudo -l -U deploy` says `deploy` is not allowed to run sudo. It can deploy content without being able to change the system.

![directory permissions, the deploy success, the auditor failure, the file listing and the sudo check](screenshots/S6-permissions.png)

*Directory permissions, the `deploy` success, the `auditor` failure, the file listing and the sudo check.*

### Health check

The script writes one line a minute with a timestamp, whether nginx is active, the HTTP status code from `localhost`, and disk usage:

```
2026-11-18 16:33:01 nginx=active http=200 disk=8%
```

Cron runs it as root from `/etc/cron.d/healthcheck`. I confirmed the schedule by reading the log and also `journalctl -u cron`, which shows the `CMD (/usr/local/bin/healthcheck.sh)` entry each minute.

![the last lines of healthcheck.log and the matching cron entries in the journal](screenshots/S7-cron-log.png)

*The last lines of `healthcheck.log` and the matching cron entries in the journal.*

## Breaking it on purpose

### Outage 1: the service is stopped

I stopped nginx. The page in my browser showed `ERR_CONNECTION_REFUSED`, which means the packet reached the VM and nothing was listening. That already narrows it down: the network and firewall are fine, and the service is the problem.

![the browser error](screenshots/S8-refused.png)

*The browser error.*

Then I diagnosed it as I would on a real server:

1. `systemctl is-active nginx` said `inactive`, and `systemctl status nginx` showed the service as dead with a clean stop.
2. `ss -tlnp | grep :80` showed nothing listening.
3. `journalctl -u nginx` showed the stop request.
4. `healthcheck.log` had gone to `nginx=DOWN http=000`, so the check had been recording the outage minute by minute.

`systemctl start nginx` fixed it.

![systemctl status, empty ss output, the journal and the DOWN lines](screenshots/S9-diagnose-stop.png)

*`systemctl` status, empty `ss` output, the journal and the DOWN lines.*

### Outage 2: a bad config

I put a typo into the default site file and restarted nginx. This time `systemctl start` failed, and the status showed `exit-code` with `status=1/FAILURE`. The journal said the configuration test had failed. Running `sudo nginx -t` gave the exact answer: an invalid `listen` parameter in `/etc/nginx/sites-enabled/default` at line 23. I reverted the edit, tested again, and started the service.

The lesson was to run `nginx -t` before every reload. A syntax error in a config file takes the whole server down.

![status, the journal and the nginx -t error naming the file and line](screenshots/S10-diagnose-config.png)

*`status`, the journal and the `nginx -t` error naming the file and line.*

### The timeline

The health check log covers both outages. It shows a run of `DOWN` lines, a short recovery, a second run of `DOWN` lines and then `active` again. Reading a log like this to work out when something broke and for how long is the main use of the script.

![tail -n 15 healthcheck.log showing both outages](screenshots/S11-recovery-timeline.png)

*`tail -n 15 healthcheck.log` showing both outages.*

## What I would change

The health check only tells me something is wrong after the fact, and I had to go and read the log. In Stage 4 the logs go into Log Analytics, and in Stage 5 they show on a dashboard, so the same information reaches me without logging in.

## Files

- `files/healthcheck.sh`: the check script
- `files/healthcheck.cron`: the `/etc/cron.d/healthcheck` entry
- `screenshots/`: the images above

The page itself, `index.html`, is in `03-two-tier-azure/files/`, because the final version is the status page from Stage 3.
