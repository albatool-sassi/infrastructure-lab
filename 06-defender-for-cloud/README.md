# Stage 6: Security assessment with Defender for Cloud

I wanted to see what Microsoft's own tooling says about the lab, fix something it flagged, and record the score before and after. I kept this to the free tier on purpose.

## Setup: free tier only

Defender for Cloud has a free posture assessment, Foundational CSPM, and a lot of paid plans. I left Foundational CSPM on and every paid plan off. That includes Defender CSPM and the workload protection plans for servers, storage, containers and the rest, which bill per resource per month.

![the CSPM plans, with Foundational CSPM free and Defender CSPM off](screenshots/S40a.png)

*The CSPM plans, with Foundational CSPM free and Defender CSPM off.*

![the workload protection plans, all off](screenshots/S40b.png)

*The workload protection plans, all off.*

## Baseline

Before changing anything, Defender listed 18 recommendations and a secure score of 10%.

![security posture before, showing 18 recommendations and 10%](screenshots/S41.png)

*Security posture before, showing 18 recommendations and 10%.*

Each VM had five open recommendations:

| Severity | Recommendation |
|---|---|
| High | Machines should be configured to periodically check for missing system updates |
| High | Linux virtual machines should enable Azure Disk Encryption or EncryptionAtHost |
| Medium | Virtual machines and scale sets should have encryption at host enabled |
| Medium | Guest Configuration extension should be installed on machines |
| Low | Azure Backup should be enabled for virtual machines |

![the five recommendations on vm-web-01](screenshots/S42b.png)

*The five recommendations on `vm-web-01`.*

![the same five on vm-backend-01](screenshots/S42c.png)

*The same five on `vm-backend-01`.*

## The fix

I picked the first one. It is high severity, it is cheap to fix, and I could explain it: the VMs were not set to check for missing updates on a schedule. The recommendation names the property, `AssessmentMode`, which should be `AutomaticByPlatform`. That tells Azure to run the update assessment itself and report what is missing. It does not install anything.

![the recommendation page, with vm-web-01 and vm-backend-01 as the affected resources](screenshots/S42a.png)

*The recommendation page, with `vm-web-01` and `vm-backend-01` as the affected resources.*

I used the Fix action on both VMs and Defender reported the remediation as successful.

![the remediation successful notification](screenshots/S43.png)

*The remediation successful notification.*

## After

Each VM dropped to four recommendations, the total fell from 18 to 16, and the secure score went from 10% to 43%.

![vm-web-01 with four recommendations](screenshots/S44a.png)

*`vm-web-01` with four recommendations.*

![vm-backend-01 with four recommendations](screenshots/S44b.png)

*`vm-backend-01` with four recommendations.*

![security posture after, showing 16 recommendations and 43%](screenshots/S45.png)

*Security posture after, showing 16 recommendations and 43%.*

The score moved a lot for one fix, and it does not move in step with the number of fixes. I would not read much into the number. The useful part is the list of findings and knowing which ones I understand.

## What I left open

The remaining four recommendations on each VM are still open. Encryption at host needs a subscription feature to be enabled and the VM to be redeployed, and Azure Backup adds storage cost. I also did not need the Guest Configuration extension for anything in this project. I preferred a before and after that shows one change I understand over clearing the list without knowing what each item does.

The fix is also in Terraform now. The VMs in Stage 8 set `patch_assessment_mode = "AutomaticByPlatform"`, so a rebuilt VM does not bring the recommendation back.

## What went wrong

Defender for Cloud showed as unregistered at first. The subscription had not registered the `Microsoft.Security` resource provider. Registering it fixed that. Recommendations also take several minutes to refresh after a change, so the first look at the numbers after a fix can be stale.
