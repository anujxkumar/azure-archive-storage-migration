# Large data move to Azure Blob Archive over private endpoints

> **Use this when:** hundreds of TB of cold data (old projects, imaging, research data, backups) must move to **Azure Blob Storage, Archive tier**, the storage account is reached through **private endpoints**, and AzCopy keeps failing with **401 / NoAuthenticationInformation / 403**.
> **Platforms:** Azure Storage (Hot/Cool/Cold/Archive), Private Endpoints, Private DNS + DNS Private Resolver, AzCopy v10, Azure Backup, Az PowerShell, Azure CLI, Terraform  ·  **Effort:** weeks (data volume bound)  ·  **Risk:** Medium (cost traps: rehydration, early deletion)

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
1. `terraform/` or portal: account, private endpoint, DNS, lifecycle.
2. DNS from the copy host and on-prem ([private-endpoint-dns-multi-region.md](docs/private-endpoint-dns-multi-region.md)).
3. `scripts/Test-StorageAccess.ps1` must pass before the first copy.
4. [azcopy-runbook.md](docs/azcopy-runbook.md) per wave.

## 5. Validation & testing
- Per wave: source file count/bytes vs `Get-ArchiveInventory.ps1`; AzCopy job summary *Completed* with 0 failed.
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

## 9. Handover
Account + container map, DNS design, roles, wave log with job IDs and counts, retention settings, rehydration procedure.
