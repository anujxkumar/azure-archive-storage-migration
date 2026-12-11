# Large data move to Azure Blob Archive over private endpoints

> **Use this when:** hundreds of TB of cold data (old projects, imaging, research data, backups) must move to **Azure Blob Storage, Archive tier**, the storage account is reached through **private endpoints**, and AzCopy keeps failing with **401 / NoAuthenticationInformation / 403**.
> **Platforms:** Azure Storage (Hot/Cool/Cold/Archive), Private Endpoints, Private DNS + DNS Private Resolver, AzCopy v10, Azure Backup, Az PowerShell, Azure CLI, Terraform  ·  **Effort:** weeks (data volume bound)  ·  **Risk:** Medium (cost traps: rehydration, early deletion)

> [!NOTE]
> **In plain words:** Old project files, scans and backups fill expensive disks but are rarely opened. Azure's Archive tier is like a cheap storage unit across town: very low cost per terabyte, but it takes hours to get something back. This guide moves hundreds of terabytes there over a private connection, and fixes the access-denied errors (401 and 403) that usually stop the copy halfway.
>
> **Who it helps:** Organisations sitting on large amounts of rarely used data on file servers or NAS boxes.  
> **What you end up with:** Cold data in Azure at a fraction of the cost, copied securely, with rules that move it to Archive automatically.  
> **Real-world size:** Weeks, depending on how much data there is. The guide also explains the cost traps: early-deletion and retrieval fees.

**At a glance**

```mermaid
flowchart LR
  A["On-prem file servers<br/>hundreds of TB"] -- "AzCopy + Entra auth" --> B["Private endpoint"]
  B --> C["Storage account<br/>Blob, Hot or Cool"]
  C -- "lifecycle rule" --> D["Archive tier"]
  E["Private DNS zone<br/>linked to VNets"] -.-> B
  F["Backup retention<br/>and immutability"] -.-> D
```

## Contents
- [Repository contents](#repository-contents)
- [1. Overview & scope](#1-overview--scope)
- [2. Review / discovery](#2-review--discovery)
- [3. Planning](#3-planning)
- [4. Deployment / configuration](#4-deployment--configuration)
- [5. Validation & testing](#5-validation--testing)
- [6. Rollback](#6-rollback)
- [7. Findings & exceptions](#7-findings--exceptions)
- [8. Lessons learned](#8-lessons-learned)
- [References](#references)

## Repository contents
| Path | What it is |
|---|---|
| [`docs/sizing-and-transfer-options.md`](docs/sizing-and-transfer-options.md) | How long ~200+ TB takes at your bandwidth; AzCopy vs Data Box; Archive tier cost rules |
| [`docs/azcopy-runbook.md`](docs/azcopy-runbook.md) | Login options, copy/sync to Archive, resume, logs, tuning, verification |
| [`docs/azcopy-auth-troubleshooting.md`](docs/azcopy-auth-troubleshooting.md) | NoAuthenticationInformation, 401, 403 AuthorizationPermissionMismatch / AuthorizationFailure: cause → fix |
| [`docs/private-endpoint-dns-multi-region.md`](docs/private-endpoint-dns-multi-region.md) | Private DNS across two regions and on-prem (resolver inbound endpoints, conditional forwarders) |
| [`docs/backup-and-retention.md`](docs/backup-and-retention.md) | Retention scheme (30 d / 8 w / 12 m / 7 y), soft delete, immutability options |
| [`scripts/Test-StorageAccess.ps1`](scripts/Test-StorageAccess.ps1) | From the copy host: DNS → private IP?, TCP 443, your data-plane roles, a test write |
| [`scripts/azcopy-archive-copy.sh`](scripts/azcopy-archive-copy.sh) | Wrapper: login check, copy to Archive tier, failed-transfer report |
| [`scripts/Get-ArchiveInventory.ps1`](scripts/Get-ArchiveInventory.ps1) | Count/size per access tier and container (verification and cost) |
| [`terraform/`](terraform) | Storage account (no public access), private endpoint + DNS zone group, lifecycle to Archive, Recovery Services vault + VM backup policy |

---

## 1. Overview & scope
~~~text
On-prem file servers / NAS ──(ExpressRoute or S2S VPN)──► Private endpoint (blob) ──► Storage account
        ▲ AzCopy host (Entra login)                                                    └ containers → Archive tier
        └ DNS: <account>.blob.core.windows.net → privatelink → 10.x private IP
~~~

## 2. Review / discovery
| Item | Why |
|---|---|
| Total size, file count, average file size | Small files dominate transfer time; Archive has per-operation costs |
| Bandwidth actually available (and allowed during business hours) | Decides AzCopy vs Data Box ([sizing](docs/sizing-and-transfer-options.md)) |
| Will anyone need to read this data, how fast? | Archive rehydration takes hours; maybe Cold tier instead |
| Retention/legal requirements | Immutability, lifecycle, deletion rules |
| Network path to the private endpoint, DNS servers used by the copy host | The #1 source of auth/403 confusion |
| Identity running AzCopy | Data-plane RBAC role needed |

## 3. Planning
| Decision | Choice |
|---|---|
| Account | StorageV2, LRS/ZRS per resilience need, **public network access disabled**, private endpoint for blob |
| Upload directly to Archive | `--block-blob-tier=Archive` (avoids paying for Hot then lifecycle) |
| Auth | Entra ID (`azcopy login` or Azure CLI token), role **Storage Blob Data Contributor** on the container/account. No account keys or long SAS |
| Waves | By share/department; one AzCopy job per wave; log kept |
| Verification | File counts + bytes per wave; `--put-md5` for integrity |

## 4. Deployment / configuration
### Step 1 – Storage account, private endpoint, lifecycle
With Terraform in [`terraform/`](terraform) (account with public access disabled, blob private endpoint + DNS zone group, lifecycle rule, Recovery Services vault + VM backup policy):
```bash
cd terraform && terraform init && terraform plan -out st.tfplan && terraform apply st.tfplan
```
Or with Azure CLI:
```bash
az storage account create -n starchive01 -g rg-archive -l eastus --sku Standard_LRS --kind StorageV2 \
  --public-network-access Disabled --allow-shared-key-access false --min-tls-version TLS1_2
az storage container create --account-name starchive01 -n archive-projects --auth-mode login
SAID=$(az storage account show -n starchive01 -g rg-archive --query id -o tsv)
az network private-endpoint create -n pe-starchive01-blob -g rg-archive --vnet-name vnet-hub --subnet snet-pe \
  --private-connection-resource-id $SAID --group-id blob --connection-name starchive01-blob
az network private-endpoint dns-zone-group create -g rg-archive --endpoint-name pe-starchive01-blob -n default \
  --private-dns-zone privatelink.blob.core.windows.net --zone-name blob
```

### Step 2 – Data-plane role for the copy identity
Account keys stay off; AzCopy uses Entra ID, so the person or managed identity running it needs **Storage Blob Data Contributor**:
```bash
az role assignment create --assignee <user-or-identity> --role "Storage Blob Data Contributor" \
  --scope "$SAID/blobServices/default/containers/archive-projects"
```
Role assignments take up to 10 minutes to apply.

### Step 3 – DNS from every network that copies
The name must resolve to the **private** IP from the copy host, from on-prem and from each region. Full design in [`docs/private-endpoint-dns-multi-region.md`](docs/private-endpoint-dns-multi-region.md):
1. Link the `privatelink.blob.core.windows.net` zone to every hub (and spoke) VNet that resolves it.
2. Deploy a **DNS Private Resolver** inbound endpoint in each hub.
3. On-prem DNS: conditional forwarder for **`blob.core.windows.net`** (the public zone, not only `privatelink`) to the resolver inbound IPs.
4. Check from each network:
   ```powershell
   Resolve-DnsName starchive01.blob.core.windows.net -Server <dns-server>   # expect a 10.x address
   ```

### Step 4 – Access test before the first copy
Run [`Test-StorageAccess.ps1`](scripts/Test-StorageAccess.ps1) on the copy host. It checks DNS → private IP, TCP 443, your data-plane role and a test write:
```powershell
Connect-AzAccount -Tenant <tenant-id>
.\scripts\Test-StorageAccess.ps1 -StorageAccount starchive01 -Container archive-projects -DnsServer 10.10.0.4
```
Every check must say **PASS**. If not, see [`docs/azcopy-auth-troubleshooting.md`](docs/azcopy-auth-troubleshooting.md).

### Step 5 – Log in AzCopy (pick one)
```bash
azcopy login --tenant-id <tenant-id>                      # interactive, pinned to the tenant
az login --tenant <tenant-id>; export AZCOPY_AUTO_LOGIN_TYPE=AZCLI   # reuse Azure CLI (best for long jobs)
export AZCOPY_AUTO_LOGIN_TYPE=MSI                          # copy host is an Azure VM with a managed identity
```
Test: `azcopy list "https://starchive01.blob.core.windows.net/archive-projects" --running-tally`.

### Step 6 – Copy each wave straight to Archive
With the wrapper [`azcopy-archive-copy.sh`](scripts/azcopy-archive-copy.sh) (arguments: source, destination, optional Mbps cap; it writes the job ID and a failed-transfer report):
```bash
bash scripts/azcopy-archive-copy.sh "/mnt/share/ProjectsA" \
  "https://starchive01.blob.core.windows.net/archive-projects/ProjectsA" 500
```
Or directly (details in [`docs/azcopy-runbook.md`](docs/azcopy-runbook.md)):
```bash
azcopy copy "/mnt/share/ProjectsA" "https://starchive01.blob.core.windows.net/archive-projects/ProjectsA" \
  --recursive --block-blob-tier=Archive --put-md5 --overwrite=ifSourceNewer --log-level=WARNING --output-level=essential
azcopy jobs show <job-id> --with-status=Failed     # list failures
azcopy jobs resume <job-id>                        # continue after an interruption
```
Tuning: `AZCOPY_CONCURRENCY_VALUE` (many small files), `--cap-mbps` (business hours), `azcopy benchmark` before the real run, and `AZCOPY_LOG_LOCATION` / `AZCOPY_JOB_PLAN_LOCATION` on a big disk.

### Step 7 – Retention and protection
Apply the retention scheme in [`docs/backup-and-retention.md`](docs/backup-and-retention.md): blob soft delete (30 days), Azure Backup policy for the VMs (daily 30 d / weekly 8 w / monthly 12 m / yearly 7 y), and immutability (time-based retention) where legal hold applies.

## 5. Validation & testing
- Per wave: source file count/bytes vs [`Get-ArchiveInventory.ps1`](scripts/Get-ArchiveInventory.ps1); AzCopy job summary *Completed* with 0 failed.
  ```powershell
  .\scripts\Get-ArchiveInventory.ps1 -StorageAccount starchive01 -Container archive-projects -Prefix ProjectsA
  ```
- Test rehydration of one file (priority Standard) and confirm the time and cost are acceptable to the data owner.

## 6. Rollback
Source data stays until the wave is verified and signed off. Don't delete sources before then. Deleting from Archive within 180 days costs the early-deletion charge.

## 7. Findings & exceptions
| # | Finding | Handling |
|---|---|---|
| F1 | AzCopy failed with `NoAuthenticationInformation` | The request went out without a token (not logged in for that user/session, or auto-login env not set) — [troubleshooting](docs/azcopy-auth-troubleshooting.md) |
| F2 | HTTP 401 after login | Token for the wrong tenant / expired session on long jobs; log in with `--tenant-id` or use the CLI token source |
| F3 | Name resolved to the public IP from one region / on-prem | Private DNS not linked / forwarded for that network; fixed with resolver inbound endpoint + conditional forwarder |
| F4 | ~222 TB moved to Archive | Done in waves; Archive cost rules explained to the data owner up front |

## 8. Lessons learned
1. Run the **access test** (DNS + role + test write) before blaming AzCopy.
2. Upload straight to **Archive**; don't land in Hot and wait for lifecycle.
3. Explain **rehydration time** and **180-day early deletion** to the data owner before the first TB.
4. Keep every AzCopy job ID and log; they're your evidence of what moved.

---

## Symptoms and error messages this guide helps with

If you searched for one of these, you're in the right place:

- **AzCopy: `NoAuthenticationInformation` / HTTP 401 when copying to Blob storage**: The request had no valid identity: SAS missing or Entra login not used for that call.
- **`AuthorizationPermissionMismatch` (403) with AzCopy and Entra ID**: The identity has a management role but not a data role such as Storage Blob Data Contributor.
- **`This request is not authorized to perform this operation` behind a private endpoint**: Storage firewall is blocking the source, or DNS resolves the public IP instead of the private endpoint.
- **Private endpoint DNS resolution across regions / private DNS zone not used**: Cross-region private DNS zone linking.
- **`BlobArchived`: operation not permitted on an archived blob**: Archive tier needs rehydration before reads.

## References
**Microsoft Learn: storage and AzCopy**
- [Blob access tiers (Hot, Cool, Cold, Archive)](https://learn.microsoft.com/azure/storage/blobs/access-tiers-overview)
- [Rehydrate blobs from the Archive tier](https://learn.microsoft.com/azure/storage/blobs/archive-rehydrate-overview)
- [Set a blob's access tier](https://learn.microsoft.com/azure/storage/blobs/access-tiers-online-manage)
- [Lifecycle management policies](https://learn.microsoft.com/azure/storage/blobs/lifecycle-management-overview)
- [Get started with AzCopy](https://learn.microsoft.com/azure/storage/common/storage-use-azcopy-v10)
- [Authorize AzCopy with Microsoft Entra ID](https://learn.microsoft.com/azure/storage/common/storage-use-azcopy-authorize-user-identity)
- [Optimize and troubleshoot AzCopy](https://learn.microsoft.com/azure/storage/common/storage-use-azcopy-configure)
- [Azure Data Box](https://learn.microsoft.com/azure/databox/data-box-overview)

**Private endpoints and DNS**
- [Private endpoints for Azure Storage](https://learn.microsoft.com/azure/storage/common/storage-private-endpoints)
- [Private endpoint DNS configuration](https://learn.microsoft.com/azure/private-link/private-endpoint-dns)
- [Azure DNS Private Resolver](https://learn.microsoft.com/azure/dns/dns-private-resolver-overview)
- [Azure Storage firewalls and virtual networks](https://learn.microsoft.com/azure/storage/common/storage-network-security)

**Protection**
- [Blob soft delete](https://learn.microsoft.com/azure/storage/blobs/soft-delete-blob-overview)
- [Immutable storage for blobs](https://learn.microsoft.com/azure/storage/blobs/immutable-storage-overview)
- [Back up Azure VMs to a Recovery Services vault](https://learn.microsoft.com/azure/backup/backup-azure-arm-vms-prepare)

**Terraform (azurerm)**
- [azurerm_storage_account](https://registry.terraform.io/providers/hashicorp/azurerm/latest/docs/resources/storage_account)
- [azurerm_private_endpoint](https://registry.terraform.io/providers/hashicorp/azurerm/latest/docs/resources/private_endpoint)
- [azurerm_storage_management_policy](https://registry.terraform.io/providers/hashicorp/azurerm/latest/docs/resources/storage_management_policy)
- [azurerm_recovery_services_vault](https://registry.terraform.io/providers/hashicorp/azurerm/latest/docs/resources/recovery_services_vault)
- [azurerm_backup_policy_vm](https://registry.terraform.io/providers/hashicorp/azurerm/latest/docs/resources/backup_policy_vm)
