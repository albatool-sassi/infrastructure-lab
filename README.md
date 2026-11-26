# Infrastructure lab: an internal status page on Azure

I built this project to get hands-on with the infrastructure side of cloud work: networking, Linux administration, monitoring, access control and rebuilding an environment from code. I started with a network simulation in Packet Tracer, then built the same ideas in Azure, and finished by recreating the network and servers in Terraform.

The scenario is an internal status page for an engineering team. It is small on purpose, so I could explain every part of it, and every firewall rule in terms of what the page actually needs.

## What I built

Visitors reach a web server over HTTP. The web server passes requests for `/api/` to a small Flask API on a second server in a private subnet, and that API only accepts traffic from the web subnet. I log in to the web server over SSH from my own IP address, and to the backend through Azure Bastion. SSH logs from both servers go to a Log Analytics workspace, where a query and an alert watch for a burst of failed logins followed by a successful one.

> **Add architecture diagram here** (made in Stage 9): web tier, backend tier, NAT gateway, Bastion Developer, and the log path into `law-infra-lab`.

| Resource | Type | What it does |
|---|---|---|
| `rg-infra-lab` | Resource group | Holds everything, in Sweden Central |
| `vnet-lab-tf` | Virtual network, 10.0.0.0/16 | One network with two subnets |
| `snet-web` | Subnet, 10.0.1.0/24 | Web tier |
| `snet-backend` | Subnet, 10.0.2.0/24 | Backend tier |
| `nsg-web-tf` | Network security group | SSH from my IP, HTTP from the internet |
| `nsg-backend-tf` | Network security group | API port from the web subnet, SSH from Bastion, everything else denied |
| `natgw-lab-tf` | NAT gateway | Outbound internet for the backend subnet only |
| `vm-web-01` | Ubuntu 24.04, Standard_B2ts_v2 | nginx, has the only public IP |
| `vm-backend-01` | Ubuntu 24.04, Standard_B2ts_v2 | Flask API run by gunicorn, no public IP |
| `law-infra-lab` | Log Analytics workspace | Stores Syslog from both VMs |
| `dcr-syslog-lab` | Data collection rule | Decides which logs are collected |
| `ssh-burst-then-success` | Alert rule | Emails me when the SSH pattern appears |

A note on names. Stages 1 to 7 use the names from the version I built by hand (`vnet-lab`, `nsg-web`, `nsg-backend`, `natgw-lab`). The Terraform version in Stage 8 adds `-tf` to the network resources, because both sets existed side by side for a while. The VMs have the same names in both.

## Stages

| Stage | Folder | What it covers |
|---|---|---|
| 0 | [`00-packet-tracer`](00-packet-tracer/) | Three-zone network and an ACL in Packet Tracer, plus three deliberate faults |
| 1 | [`01-azure-vm-nsg`](01-azure-vm-nsg/) | Resource group, VNet, first VM, key-only SSH, NSG tested from both sides |
| 2 | [`02-linux-ops`](02-linux-ops/) | nginx under systemd, users and permissions, cron health check, two outages |
| 3 | [`03-two-tier-azure`](03-two-tier-azure/) | Private backend, NAT gateway, Bastion, NSG rules, a rule-order fault |
| 4 | [`04-logging-detection`](04-logging-detection/) | Log Analytics, collection rule, KQL detection and an email alert |
| 5 | [`05-monitoring-workbook`](05-monitoring-workbook/) | Operations workbook with four tiles |
| 6 | [`06-defender-for-cloud`](06-defender-for-cloud/) | Free-tier security assessment, one fix, score before and after |
| 7 | [`07-identity-access`](07-identity-access/) | Entra test users and groups, least-privilege RBAC, allowed and denied actions |
| 8 | [`08-terraform`](08-terraform/) | Network and VMs rebuilt in Terraform, destroyed and rebuilt again |

Each folder has its own README with what I did, the evidence, and what went wrong.

## How I worked

I built Stages 1 to 7 by hand in the portal and on the VMs. I wanted to see what each setting did before writing it as code, and most of the useful problems came from doing it that way. In Stage 8 I reproduced the network and the servers in Terraform. The screenshots for Stages 1 to 7 come from the hand-built version, and the Stage 8 screenshots come from the rebuild. The resource group now contains the Terraform-built network and VMs, plus the monitoring resources I made in the portal.

Along the way I tested each control by trying to break it: blocking my own SSH, adding a rule in the wrong order, killing the API process, stopping nginx and then breaking its config, and trying actions that a test user should not be allowed to do. The write-ups include the symptoms, how I found the cause, and the fix.

## Things that went wrong

These are covered in the stage READMEs. The ones I learned most from:

- The first VM landed in an auto-created network instead of `vnet-lab`, and VMs cannot be moved between networks (Stage 1).
- A VM deployment failed with `AllocationFailed`, and the failed VM would not delete cleanly (Stage 1).
- A deny rule with a lower priority number than the allow rule took the status page down, and a 504 pointed to the network rather than the service (Stage 3).
- My first guess at the SSH log wording was wrong, so I read the real log lines before writing any query (Stage 4).
- The regional vCPU quota is 4, so the old VMs had to go before Terraform could create the new ones (Stage 8).

## Limitations

I would rather list these than have someone find them.

- HTTP only. The status page is served on port 80 with no TLS. For a real internal tool I would add a certificate and redirect HTTP to HTTPS.
- Application setup was done by hand. Terraform builds the network and servers, but nginx, the API, the users and the cron job were set up manually, and I had to repeat that on the rebuilt VMs. Cloud-init or a configuration tool would fix this.
- Not everything is in Terraform. The workspace, collection rule, alert, action group, workbook, Defender settings, Entra users and role assignments were created in the portal.
- One region, one VM per tier. There is no redundancy. A failure of either VM takes that tier down.
- Terraform state is local. That is fine for one person, but it would need a remote backend with locking for a team.
- The detection is simple. It counts failures per source IP over a fixed window, so attempts spread across many IPs would not trigger it. The threshold of 5 failures in 10 minutes is my own choice and I have not tuned it.
- Free-trial limits. The 4 vCPU regional quota shaped the VM size and the order of the rebuild.
- No backup or restore test. Defender flags this, and I left it open.

## Cost and rebuilding

I used an Azure free account, with $200 of credit for the first 30 days, and I did not upgrade to pay-as-you-go. The two VMs are the main cost. Rebuilding from scratch is covered in [`08-terraform`](08-terraform/): the Terraform creates the network and VMs, and the application files in Stages 2 and 3 get copied onto the servers by hand.

## Skills this covers

| Area | Where |
|---|---|
| Linux administration: systemd, users and groups, file permissions, cron, logs | Stages 2 and 3 |
| Networking: subnetting, routing, ACLs, NSGs, NAT, stateful and stateless filtering | Stages 0, 1 and 3 |
| Reverse proxying and service reliability | Stage 3 |
| Logging, KQL, alerting and dashboards | Stages 4 and 5 |
| Security posture and access control | Stages 6 and 7 |
| Infrastructure as code and drift checking | Stage 8 |
| Troubleshooting with evidence | Every stage |

## What is not in this repo

No SSH keys, no `terraform.tfvars`, no Terraform state, and no subscription, tenant or user IDs. Where a screenshot showed one, I covered it with a black box. A `terraform.tfvars.example` shows the values the Terraform expects.
