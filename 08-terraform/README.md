# Stage 8: Rebuilding it with Terraform

Stages 1 to 7 were built by hand. This stage reproduces the network and the two VMs as Terraform code. The aim was to prove I could rebuild the environment from a few files, and to check that the rebuilt version behaves the same as the one I made by hand.

## What is in Terraform

| File | Contents |
|---|---|
| `providers.tf` | Terraform version, the `azurerm` provider and its settings |
| `variables.tf` | `subscription_id`, `resource_group_name`, `my_ip` |
| `variables-vm.tf` | VM size, image, disk type, admin user, SSH public key path |
| `network.tf` | The network: 11 resources |
| `compute.tf` | The servers and logging hooks: 9 resources |
| `outputs.tf` | `web_public_ip` |
| `terraform.tfvars.example` | The values I set locally, with placeholders |

**`network.tf`:** `vnet-lab-tf`, `snet-web`, `snet-backend`, `nsg-web-tf`, `nsg-backend-tf`, the two NSG-to-subnet associations, `pip-natgw-lab-tf`, `natgw-lab-tf`, the public IP association, and the NAT gateway association to `snet-backend`. The NSG rules are the same ones as in Stage 3, and `nsg-web-tf` takes my IP from a variable.

**`compute.tf`:** the public IP `pip-vm-web-01-tf`, the network cards `nic-vm-web-01-tf` (10.0.1.4) and `nic-vm-backend-01-tf` (10.0.2.4), the VMs `vm-web-01` and `vm-backend-01`, the Azure Monitor Agent extension on each, and an association of each VM with `dcr-syslog-lab`.

### Decisions

- The provider is pinned to `~> 4.0`. A new major version of a provider can change behaviour, and one had just been released with breaking changes. Version 4 and later also requires `subscription_id` to be set explicitly, which is why it is a variable.
- Existing resources are read, not managed. `rg-infra-lab` and `dcr-syslog-lab` are data sources. I created them in the portal, and I did not want `terraform destroy` to be able to delete my resource group or my logging setup.
- Secrets stay out. `terraform.tfvars`, the state files and the plan files are in `.gitignore`. The SSH private key is not in the repo, and Terraform only reads the public key.
- The VMs have key-only login, a system-assigned identity (the monitoring agent uses it), and `patch_assessment_mode = "AutomaticByPlatform"`, so the Stage 6 fix is part of the build.
- The backend VM depends on the NAT gateway association, so its outbound route exists before it is needed.
- Resource names ending in `-tf`. The hand-built network still existed while I was writing the code, and Azure would not allow two resources with the same name.
- My IP is a variable. If my home IP changes, I edit `my_ip` in `terraform.tfvars` and run `terraform apply`. Terraform changes only that one NSG rule.

## What I did

### 1. The network first

I ran `terraform fmt` and `terraform validate`, then `terraform plan`, which said **11 to add, 0 to change, 0 to destroy**. I applied it and checked the portal, where the `-tf` resources were listed. Then I opened `nsg-backend-tf` and compared its rules to the hand-built `nsg-backend`: priorities 100, 110 and 4096, with the same ports and sources.

![terraform fmt, validate and the start of plan](screenshots/S54a.png)

*`terraform fmt`, `validate` and the start of `plan`.*

![the end of the plan, with vnet-lab-tf and "11 to add"](screenshots/S54b.png)

*The end of the plan, with `vnet-lab-tf` and "11 to add".*

!["Apply complete! Resources: 11 added"](screenshots/S55.png)

*"Apply complete! Resources: 11 added".*

![the -tf resources in rg-infra-lab](screenshots/S56.png)

*The `-tf` resources in `rg-infra-lab`.*

![the inbound rules of nsg-backend-tf](screenshots/S57.png)

*The inbound rules of `nsg-backend-tf`.*

### 2. Destroy and rebuild

To check it really was repeatable, I ran `terraform destroy` and got "11 destroyed", then `terraform apply` again and got "11 added". Because every setting is in the code, the second build is the same as the first.

!["Destroy complete! Resources: 11 destroyed"](screenshots/S58.png)

*"Destroy complete! Resources: 11 destroyed".*

![the rebuild, "Apply complete! Resources: 11 added"](screenshots/S59.png)

*The rebuild, "Apply complete! Resources: 11 added".*

### 3. The VMs

The plan for `compute.tf` said **9 to add**. Before applying I checked the vCPU quota, and this shaped the order of the work. Each `Standard_B2ts_v2` has 2 vCPUs. The regional limit on this subscription is 4, and a free trial cannot raise it, so only two of these VMs fit. The hand-built VMs had to be deleted before the Terraform ones could be created, and they use the same names anyway.

I applied it and got "9 added" and the output `web_public_ip`. Afterwards the quota page showed 4 of 4 vCPUs in use.

![the start of terraform plan for the VMs](screenshots/S60a.png)

*The start of `terraform plan` for the VMs.*

!["Plan: 9 to add, 0 to change, 0 to destroy"](screenshots/S60b.png)

*"Plan: 9 to add, 0 to change, 0 to destroy".*

![the quota page before the apply, with no vCPUs in use](screenshots/S61.png)

*The quota page before the apply, with no vCPUs in use.*

![the start of terraform apply for the VMs](screenshots/S62a.png)

*The start of `terraform apply` for the VMs.*

!["Apply complete! Resources: 9 added" and the web_public_ip output](screenshots/S62b.png)

*"Apply complete! Resources: 9 added" and the `web_public_ip` output.*

![the VMs listed in rg-infra-lab](screenshots/S63a.png)

*The VMs listed in `rg-infra-lab`.*

![the quota page at 4 of 4](screenshots/S63b.png)

*The quota page at 4 of 4.*

### 4. Does the rebuilt version behave the same?

Terraform builds the machines, but not what runs on them. The nginx config, the API, the users, and the cron job came back by repeating the manual steps from Stages 2 and 3 with the files in this repo. Then I ran the same checks as before:

| Check | Result | Evidence |
|---|---|---|
| API listening on 5000, running as `statusapi`, file permissions correct | Yes | S64a |
| Kill the API, systemd restarts it | Process ID changed, back within seconds | S64b |
| nginx active and enabled, `deploy` can write, `auditor` cannot, `deploy` has no sudo | Yes | S64c |
| Health check log and cron entries | One line a minute, `nginx=active http=200` | S64d |
| Proxy path and NSG tests: API reachable on 5000, SSH to the backend times out from the web VM | Yes | S64e |
| Status page in the browser with live backend data | Yes | S64f |
| Both VMs reporting a heartbeat to `law-infra-lab` | Yes | S65 |

The heartbeat result is the one I liked. I did nothing for logging on the new VMs by hand. The monitoring agent extension and the data collection rule association are in `compute.tf`, so logging came back as part of the build.

![the API running as statusapi, with ls -l of the unit file and app.py](screenshots/S64a.png)

*The API running as `statusapi`, with `ls -l` of the unit file and `app.py`.*

![the kill -9 and the restart in the journal](screenshots/S64b.png)

*The `kill -9` and the restart in the journal.*

![nginx status, the permission tests and the nginx processes](screenshots/S64c.png)

*Nginx status, the permission tests and the nginx processes.*

![the health check log and the cron journal](screenshots/S64d.png)

*The health check log and the cron journal.*

![the proxy checks and the nc tests from the web VM](screenshots/S64e.png)

*The proxy checks and the `nc` tests from the web VM.*

![the status page](screenshots/S64f.png)

*The status page.*

![the Heartbeat query showing both VMs. This is the proof that logging was rebuilt by Terraform](screenshots/S65.png)

*The `Heartbeat` query showing both VMs. This is the proof that logging was rebuilt by Terraform.*

### 5. Clean-up and drift check

Last, I deleted the hand-built resources that the Terraform copy replaced, so `rg-infra-lab` holds only the Terraform-managed network and VMs, plus the monitoring resources from the portal. Then I ran `terraform plan` to check for drift, meaning any difference between what the code says and what exists. It reported no changes, and the live site still worked.

> **Add S66 here** (optional, not taken yet): `terraform plan` ending with "No changes. Your infrastructure matches the configuration."

![rg-infra-lab overview after cleanup](screenshots/S67a.png)

*`rg-infra-lab` overview after cleanup.*

![the resource list, first part](screenshots/S67b.png)

*The resource list, first part.*

![the resource list, second part](screenshots/S67c.png)

*The resource list, second part.*

## What went wrong

- Removing the hand-built NAT gateway. The Save button was greyed out when I tried to untick the subnet, because a NAT gateway has to have at least one subnet selected. The fix was the **Disassociate** button in the toolbar, and then deleting the gateway.
- Deleting the old virtual network. The delete was blocked by a Bastion resource, `vnet-lab-bastion`, which the portal had created when I first connected. I deleted the Bastion first and the network afterwards.
- My IP changing. Covered above, and it is the reason `my_ip` is a variable.

## Limitations

- The state is stored locally. That is fine for one person, but a team would need a remote backend with locking.
- The application setup is manual. A rebuilt VM comes back as a clean Ubuntu install, and I repeated the nginx and API steps by hand. The next step would be cloud-init, so the VM configures itself on first boot.
- Only the network and VMs are in Terraform. The workspace, collection rule, alert, action group, workbook, Defender settings, users and role assignments are still portal work, and `terraform plan` knows nothing about them.
- The Bastion resource, `vnet-lab-tf-bastion`, was created by the portal when I connected and is not managed by Terraform.
- The deny rule on `nsg-backend-tf` is named `Deny-All`, and in the hand-built version it was `Deny-All-Inbound`. The behaviour is the same.

## Running it

You need Terraform 1.5 or later, the Azure CLI, an SSH key pair, and an Azure subscription that already has `rg-infra-lab` and the data collection rule `dcr-syslog-lab`.

```
az login
cd 08-terraform
copy terraform.tfvars.example terraform.tfvars
terraform init
terraform plan
terraform apply
```

Edit `terraform.tfvars` first with your subscription ID and public IP. The SSH public key is read from `~/.ssh/lab_tf_key.pub` by default. Azure requires multi-factor authentication for create, update and delete operations from the CLI and Terraform, so expect to be prompted when you sign in. After the apply, copy the files from Stages 2 and 3 onto the VMs.
