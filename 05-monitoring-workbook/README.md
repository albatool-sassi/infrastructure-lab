# Stage 5: Monitoring workbook

In Stage 2 I had to log in and read a file to find out the web server was down. This stage puts the same information on one page. I built an Azure Monitor workbook with four tiles, each answering a question I would ask first if something looked wrong.

The workbook is saved in `rg-infra-lab` as **Infra Lab Operations**, with a heading, "Infra Lab – Operations Overview", above the tiles. The screenshots are dated 21/11/2026, from the hand-built version of the lab.

## The four tiles

| Tile | Question it answers | Source |
|---|---|---|
| VM heartbeat | Is each VM alive and reporting? | `Heartbeat` table |
| Failed SSH logins | Is someone trying to get in? | `Syslog` table |
| Service events | Did nginx or the API stop, fail or restart? | `Syslog` table |
| CPU | Is either VM under load? | Platform metrics |

### 1. VM heartbeat

The agent sends a heartbeat about once a minute. The query takes the latest heartbeat per VM, works out how many minutes ago that was, and marks it `Healthy` if it is 5 or less and `No heartbeat` if not. I used a table rather than a chart, because the answer I want is a state for each machine, not a trend.

Both VMs show `Healthy` with 0 minutes since the last heartbeat.

![the heartbeat tile with both VMs Healthy](screenshots/S36.png)

*The heartbeat tile with both VMs Healthy.*

### 2. Failed SSH logins over time

This uses the same failure filter as the detection in Stage 4, so the chart and the alert agree about what counts as a failure. It counts failures per hour for each VM over the last 7 days.

When I first built the tile it was empty. I had set the range to 24 hours, and my last test logins were about 44 hours earlier. An empty chart was the correct result for that window. I widened the range to 7 days and switched from 15 minute bins to hourly ones, because 15 minute bins over a week are too sparse to read. The burst from my tests on 19 November now shows as a spike on `vm-web-01`.

![the failed logins chart with the spike on vm-web-01](screenshots/S37.png)

*The failed logins chart with the spike on `vm-web-01`.*

### 3. Service events

This reads the systemd messages in the Syslog table and labels them for `nginx` and `statusapi` as `Started`, `Stopped`, `Failed` or `Auto-restart`. The table was empty until the services had done something, so I created real events first: I restarted nginx, and I killed the API process to watch systemd bring it back.

The result shows both. For the API there is a `Failed` row with `Failed with result 'signal'`, an `Auto-restart` row from the scheduled restart job, and a `Started` row about three seconds after the failure. For nginx there are matching `Stopped` and `Started` pairs.

There is no `Stopped` row for `statusapi`. That is correct, because `kill -9` makes systemd record a failure from a signal, not a clean stop.

![the service events table](screenshots/S39.png)

*The service events table.*

### 4. CPU

Average `Percentage CPU` for both VMs on one chart. It sits around 1% for both, 0.93% for `vm-web-01` and 1.12% for `vm-backend-01` over the period shown, which is what I expect from a status page with almost no traffic.

![the CPU chart for both VMs](screenshots/S38.png)

*The CPU chart for both VMs.*

## Limitations

- It is a dashboard, so it only helps if someone looks at it. The only thing that notifies me is the SSH alert from Stage 4. A missing heartbeat or a service failure does not send an alert.
- The tiles are queries over the last few days. For longer history I would need to think about retention.
- I made it in the portal, so it is not in Terraform.
