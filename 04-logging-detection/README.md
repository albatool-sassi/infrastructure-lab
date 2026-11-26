# Stage 4: Logging and detection

The goal was to get SSH logs from both VMs into one place, work out from the real log lines what a failed login looks like, and write a detection for a pattern that is more interesting than failed logins alone: a burst of failures followed by a success from the same address. That pattern is what a guessed or stolen credential looks like. I tied it to an email alert.

> **Add logging path diagram here** (made in Stage 9): `vm-web-01` and `vm-backend-01` with Azure Monitor Agent, `dcr-syslog-lab`, `law-infra-lab`, `ssh-burst-then-success` and `ag-lab-email`.

## What I built

| Piece | Detail |
|---|---|
| Workspace | `law-infra-lab`, Sweden Central, default pricing and 30-day retention |
| Collection rule | `dcr-syslog-lab`, Linux, Syslog facilities `auth`, `authpriv`, `cron` and `daemon` from Info up |
| Agent | Azure Monitor Agent, installed on both VMs through the rule |
| Alert rule | `ssh-burst-then-success`, severity 2 |
| Action group | `ag-lab-email`, sends an email to me |

![the law-infra-lab overview](screenshots/S27-workspace.png)

*The `law-infra-lab` overview.*

![dcr-syslog-lab data sources, showing Linux Syslog going to law-infra-lab](screenshots/S28-dcr.png)

*`dcr-syslog-lab` data sources, showing Linux Syslog going to `law-infra-lab`.*

![the rule's JSON showing the four facility names and the log levels](screenshots/S28b-dcr-json.png)

*The rule's JSON showing the four facility names and the log levels.*

![azuremonitoragent active on vm-web-01](screenshots/S29a-agent-active-webVM.png)

*`azuremonitoragent` active on `vm-web-01`.*

![azuremonitoragent active on vm-backend-01, through Bastion](screenshots/S29b-agent-active-bastion.png)

*`azuremonitoragent` active on `vm-backend-01`, through Bastion.*

## Reading the real log first

A query is only as good as the log wording it matches, and most tutorials assume password logins. Azure's Ubuntu images only accept keys, so I generated some failed and successful logins against my own VM and read `/var/log/auth.log` before writing anything. I used usernames that do not exist (`baduser`, `admin`, `test`) with my valid key, so the server refuses them.

![sudo grep sshd /var/log/auth.log](screenshots/S26-auth-log-raw.png)

*`sudo grep sshd /var/log/auth.log`.*

What the log showed:

- Each invalid-user attempt writes two lines. First `Invalid user baduser from <ip> port <n>`, then `Connection reset by invalid user baduser <ip> port <n> [preauth]`. If I counted both, every failure would count twice, so the query counts only the first.
- A failure for a user that exists looks different. Trying `root` or `azureuser` with no valid key gave `Connection reset by authenticating user <name> <ip> port <n> [preauth]`, with no "Invalid user" line.
- A success is `Accepted publickey for azureuser from <ip> port <n> ssh2: ...`.
- Two facilities matter. The main sshd lines arrive as `auth`, and the `pam_unix` session lines arrive as `authpriv`. Collecting only one would have missed half of it.

My first guess at the wording was `Connection closed`, and the real line says `reset`. That is why I checked. The query accepts both anyway, since a client can end the connection either way.

The agent only collects logs written after it is installed, so the first test logins never reached the workspace. I replayed the same test once data was flowing.

## Checking the data arrives

![a query of Syslog for sshd lines, showing the three kinds of message](screenshots/S30-syslog-sshd.png)

*A query of `Syslog` for sshd lines, showing the three kinds of message.*

Both VMs are reporting. The backend's logins show as coming from `168.63.129.16`, which is Bastion Developer's platform address. It confirms that Bastion sessions to the backend arrive from that address, which is the same one I allow in `nsg-backend`.

## The queries

The first two are for looking, and the third is the detection. All three are in [`queries/`](queries/).

**Every failed login, then a summary per source IP.** Both use the same filter for the four failure shapes: `Invalid user`, `Connection reset|closed by authenticating user`, `Failed password` and `Failed publickey`. The last two do not occur on these VMs because passwords are off, but I kept them so the query would still work on a VM that allows them. I pull the source IP and user name out of the message text with `extract`. The summary gave one row: `vm-web-01`, my IP, 5 attempts, and the five usernames I had tried.

![the per-IP summary](screenshots/S31-failed-logins.png)

*The per-IP summary.*

**The detection.** It joins successful logins to failures from the same IP on the same computer, keeps the failures in the 10 minutes before the success, and returns a row if there are at least 5.

```kusto
let lookback = 10m;
let minFailures = 5;
let failures = Syslog
| where ProcessName == "sshd"
| where SyslogMessage startswith "Invalid user"
    or SyslogMessage matches regex @"^Connection (reset|closed) by authenticating user"
    or SyslogMessage startswith "Failed password"
    or SyslogMessage startswith "Failed publickey"
| extend SourceIP = extract(@"(\d{1,3}(?:\.\d{1,3}){3}) port", 1, SyslogMessage)
| project FailTime = TimeGenerated, Computer, SourceIP;
let successes = Syslog
| where ProcessName == "sshd" and SyslogMessage startswith "Accepted"
| extend SourceIP = extract(@"from (\S+) port", 1, SyslogMessage)
| extend LoginUser = extract(@"for (\S+) from", 1, SyslogMessage)
| project SuccessTime = TimeGenerated, Computer, SourceIP, LoginUser;
successes
| join kind=inner failures on Computer, SourceIP
| where FailTime between ((SuccessTime - lookback) .. SuccessTime)
| summarize FailuresBeforeSuccess = count(), FirstFailure = min(FailTime), LastFailure = max(FailTime) by Computer, SourceIP, LoginUser, SuccessTime
| where FailuresBeforeSuccess >= minFailures
```

My replay had five failures from 17:40:19 to 17:41:22 and a success at 17:42:36, all from my IP, and the query returned one row with `FailuresBeforeSuccess` of 5.

![the detection result](screenshots/S32-burst-then-success.png)

*The detection result.*

## The alert

The alert rule runs the detection query as a custom log search.

| Setting | Value |
|---|---|
| Condition | Table rows greater than 0 |
| Evaluated | Every 5 minutes, over the last 15 minutes |
| Severity | 2 (Warning) |
| Action | `ag-lab-email` |

The 15 minute window is longer than the 10 minute lookback inside the query, so the whole pattern fits in one evaluation. I put the action group in Sweden Central rather than Global, so alert processing stays in the region with everything else. The portal's default for the region was East US, which would have been a pointless place for it.

![the alert rule overview](screenshots/S33-alert-rule.png)

*The alert rule overview.*

To trigger it I ran six failed logins and then one successful login from my laptop. The alert fired at 18:40 on 19/11/2026, about five minutes after the login at 18:35. That fits a 5 minute evaluation cycle plus the time logs take to arrive. An email followed, naming the rule and showing the count of 1 against the threshold of 0.

![the fired alert in Monitor](screenshots/S34-alert-fired.png)

*The fired alert in Monitor.*

![the alert email](screenshots/S35-alert-email.png)

*The alert email.*

## Limitations

- The detection groups by source IP, so a slow or distributed attempt from many addresses would not trigger it.
- The thresholds, 5 failures in 10 minutes, are my own choice and are untuned. On a busy server they would need to change.
- The IP pattern is IPv4 only.
- Bastion logins to the backend all come from `168.63.129.16`, so failures there would be grouped under that single address.
- It only watches SSH. Application and nginx logs are not collected.
- Query links from the portal contain tenant and subscription IDs, so I did not use them here.

## Files

- `queries/failed-logins.kql`
- `queries/failed-logins-per-ip.kql`
- `queries/burst-then-success.kql`: the detection and the alert condition
- `screenshots/`: the images above
