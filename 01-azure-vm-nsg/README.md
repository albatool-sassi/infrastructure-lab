# Stage 1: Azure foundation, first VM and the NSG

This stage sets up the network and the first server, and checks that the firewall does what I think it does. The pass mark was simple: SSH works from my IP and fails from any other address.

## What I built

| Item | Value |
|---|---|
| Resource group | `rg-infra-lab`, Sweden Central |
| Virtual network | `vnet-lab`, 10.0.0.0/16 |
| Subnets | `snet-web` 10.0.1.0/24, `snet-backend` 10.0.2.0/24 |
| NSG | `nsg-web`, attached to `snet-web` |
| VM | `vm-web-01`, Ubuntu Server 24.04 LTS, Standard_B2ts_v2, private address 10.0.1.4 |
| Login | SSH keys only, user `azureuser`, no password |

The NSG is attached to the subnet rather than the VM's network card. That way any VM I add to `snet-web` gets the same rules, and I only have one place to look. The first rule is `Allow-SSH-MyIP` at priority 100, with my public IP as the source. The VM was created with no public inbound ports of its own, so this rule is the only way in.

I chose Sweden Central because the regions I tried first would not work for this subscription. West Europe was restricted for new tenants, and UK South returned `NotAvailableForSubscription`. I picked a size from the B-series that was available in the region and that fits the free account's quota, which I covered properly in Stage 8.

## Tests

**SSH from my IP.** I connected with my private key from PowerShell on my laptop and ran `hostname`, `whoami` and `ip addr`. The address `10.0.1.4/24` shows the VM is in `snet-web` in `vnet-lab`. Azure keeps the first four addresses in every subnet, so `.4` is the first one a VM can get.

![the terminal showing the prompt, hostname, whoami and ip addr with 10.0.1.4](screenshots/S1-allowed.png)

*The terminal showing the prompt, `hostname`, `whoami` and `ip addr` with 10.0.1.4.*

**SSH from somewhere else.** I edited `Allow-SSH-MyIP` and changed the source to 203.0.113.5, an address from the documentation range that cannot be mine, then tried to connect with a 10 second timeout. It timed out.

![the Connection timed out result](screenshots/S2-blocked.png)

*The `Connection timed out` result.*

A timeout is the result I wanted, and it tells me where the problem is:

| Result | What it means |
|---|---|
| Connection timed out | Something dropped the packet before it reached the VM. This was the NSG |
| Connection refused | The packet arrived, but nothing was listening on port 22 |
| Permission denied | It reached the SSH server, and my key was rejected |

I then set the source back to my IP address, reconnected, and captured the rules page. It shows `Allow-SSH-MyIP` at 100, then the three built-in rules at 65000, 65001 and 65500. The `DenyAllInBound` rule at 65500 is what dropped my packets during the test.

![nsg-web inbound security rules, with Allow-SSH-MyIP above the default rules](screenshots/S3-nsg-rules.png)

*`nsg-web` inbound security rules, with `Allow-SSH-MyIP` above the default rules.*

### Two questions I asked myself

**Why did I not need a rule for the SSH replies?** NSGs are stateful. Once an inbound connection is allowed, the return traffic is allowed automatically. The ACL in Stage 0 was stateless, and it dropped replies that matched its deny rule.

**Why does the timeout prove `nsg-web` is attached to `snet-web`?** The VM has no firewall rules of its own and no NSG on its network card. The only thing that could have dropped the connection is the NSG on the subnet. If the association were missing, the SSH would have connected whatever the rule said.

## What went wrong

**The VM was created in the wrong network.** The creation form defaulted to a new virtual network that Azure made for me, `vnet-swedencentral-1`, and the VM's address started with 172.16 instead of 10.0.1. A VM cannot be moved between virtual networks, so I deleted it and its leftovers and created it again, picking `vnet-lab` and `snet-web` from the dropdown. I now check the private address with `ip addr` straight after the first login.

**The second attempt failed with `AllocationFailed`.** Azure said it did not have enough capacity for that size in Sweden Central. Validation had passed, because validation does not check whether hardware is free. A failed VM stays in a broken state, and it would not delete cleanly: removing the VM failed, and so did removing its public IP, because that was still attached to the VM's network card. Resources have to be removed in dependency order, with the VM first and the things it uses afterwards. Once I had cleared it out, I created the VM again with Standard_B2ts_v2 and it deployed.

**A home IP address changes.** Selecting "My IP address" stores the address as a fixed value. If my IP changes overnight, SSH times out in exactly the same way as the blocked test, even though nothing is broken. The fix is to pick My IP address again and save. In Stage 8 this is a Terraform variable.

## What I would change

SSH from a single IP is fine for a lab, but a real team would not rely on one person's home address. Bastion or a VPN is the better pattern, and I use Bastion for the backend in Stage 3.
