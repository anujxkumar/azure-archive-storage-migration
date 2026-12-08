# Backup and retention

## Recovery Services vault policy (VMs and file servers that remain)
| Point | Retention |
|---|---|
| Daily | 30 days |
| Weekly (Sunday) | 8 weeks |
| Monthly (first Sunday) | 12 months |
| Yearly (first Sunday of January) | 7 years |
Terraform: `azurerm_backup_policy_vm.long_term` in [`terraform/main.tf`](../terraform/main.tf).

## Blob data protection on the archive account
- **Soft delete** for blobs and containers (e.g. 30 days).
- **Versioning** only if files change (archive data usually doesn't; versioning in Archive adds cost).
- **Immutability** (time-based retention policy, optionally locked) if legal hold / WORM is required. Locked policies can't be shortened.
- **Resource lock** (CanNotDelete) on the account.

## Lifecycle
Data uploaded directly to Archive needs no tiering rule. Use lifecycle for data that lands in Hot/Cool by other paths (e.g. move to Archive after 90 days without modification), and to delete only when the retention period allows.
