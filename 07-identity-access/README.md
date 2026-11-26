# Stage 7: Identity and access

This stage is about giving people only the access they need, and then proving it by signing in as them. I created two test users with different jobs, put them in groups, gave the groups roles on the resource group, and tried things each user should and should not be able to do.

## Design

| User | Group | Role | Scope |
|---|---|---|---|
| `lab-reader` (Lab Reader) | `grp-lab-readers` | Reader | `rg-infra-lab` |
| `lab-vmops` (Lab VM Operator) | `grp-lab-vm-operators` | Virtual Machine Contributor | `rg-infra-lab` |

Decisions I made:

- Groups, not users. The roles go on the groups. When someone changes job, I change their group membership and nothing else. Role assignments on individual users get forgotten.
- Resource group scope. The roles apply to `rg-infra-lab` only. Neither user has any access outside it, and I did not give anyone a role on the whole subscription.
- Two roles that differ in a way I can test. Reader can look. Virtual Machine Contributor can manage VMs but not the network around them. That gives me one allowed action and one denied action for the same user.

My own account is the only Owner, inherited from the subscription.

![the two users in the directory](screenshots/S46.png)

*The two users in the directory.*

![grp-lab-readers with Lab Reader as its only member](screenshots/S47a.png)

*`grp-lab-readers` with Lab Reader as its only member.*

![grp-lab-vm-operators with Lab VM Operator as its only member](screenshots/S47b.png)

*`grp-lab-vm-operators` with Lab VM Operator as its only member.*

![access control for rg-infra-lab, showing both group assignments](screenshots/S48.png)

*Access control for `rg-infra-lab`, showing both group assignments.*

## What each user could and could not do

I signed in as each user in turn and tried the actions below.

| User | Action | Result | Evidence |
|---|---|---|---|
| `lab-reader` | Open `rg-infra-lab` and list its resources | Allowed, all 19 resources visible | S49 |
| `lab-reader` | Restart `vm-web-01` | Denied | S50 |
| `lab-vmops` | Restart `vm-web-01` | Allowed | S51 |
| `lab-vmops` | Create a rule called `rbac-test-deny` in `nsg-web` | Denied | S52 |

The denials name the exact permission that was missing. For `lab-reader` it was `Microsoft.Compute/virtualMachines/restart/action` on `vm-web-01`. For `lab-vmops` it was an action on the security rules of `nsg-web`. That second one is the useful result: a user who can restart every VM in the group still cannot open a firewall rule, because VM management and network management are separate permissions.

![lab-reader viewing the resources in rg-infra-lab](screenshots/S49.png)

*`lab-reader` viewing the resources in `rg-infra-lab`.*

![the "Failed to restart virtual machine" error for lab-reader](screenshots/S50.png)

*The "Failed to restart virtual machine" error for `lab-reader`.*

![lab-vmops restarting vm-web-01 successfully](screenshots/S51.png)

*`lab-vmops` restarting `vm-web-01` successfully.*

![the "Failed to create security rule" error for lab-vmops](screenshots/S52.png)

*The "Failed to create security rule" error for `lab-vmops`.*

## Reviewing it in the activity log

I then looked at the activity log for `rg-infra-lab`. It shows the successful restart by `lab-vmops` and my two role assignments. It did not show the two denied attempts. The portal error messages in S50 and S52 are my evidence for the denials, not the log. I would want to look at how Azure records denied actions before relying on the activity log for that, for example by sending the log to Log Analytics.

![the activity log for rg-infra-lab](screenshots/S53.png)

*The activity log for `rg-infra-lab`.*

## Limitations

- Two test users in a small lab say little about how access works in a team. There is no approval process, no time-limited access and no conditional access.
- Both users are cloud-only accounts that I created for this. They are deleted when I tear the lab down.
- The roles are built-in ones. For tighter control I could write a custom role that allows only restart and start on VMs.
