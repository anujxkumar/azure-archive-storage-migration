# AzCopy authentication and access errors

| Error | What it means | Fix |
|---|---|---|
| `NoAuthenticationInformation` (often HTTP 401) | Request had **no** credentials: no SAS in the URL and no OAuth token attached | Run `azcopy login --tenant-id ...` as the **same user/session** that runs the copy (scheduled tasks run as another account!), or set `AZCOPY_AUTO_LOGIN_TYPE` (AZCLI / MSI / SPN). Check `azcopy login status` |
| `InvalidAuthenticationInfo` / 401 with a token | Token for the **wrong tenant/audience**, or expired | Login with `--tenant-id`; for long jobs use AZCLI/MSI auto-login so tokens refresh |
| 403 `AuthorizationPermissionMismatch` | Authenticated, but **no data-plane role** | Assign *Storage Blob Data Contributor* at container/account scope; wait a few minutes. Owner/Contributor alone is **not** enough |
| 403 `AuthorizationFailure` | Blocked by **storage firewall / network**: you came in from a public IP while public access is disabled | Fix DNS so the name resolves to the private endpoint; or add the IP rule if public access is intended |
| 403 `KeyBasedAuthenticationNotPermitted` | Account keys/SAS disabled (shared key access off) | Use Entra auth |
| Timeouts / connection reset | Path to the private endpoint, proxy, firewall SSL inspection | `Test-NetConnection <account>.blob.core.windows.net -Port 443` from the host; bypass SSL inspection for `*.blob.core.windows.net` |

## Order of checks
1. `Resolve-DnsName <account>.blob.core.windows.net` → CNAME to `privatelink.blob.core.windows.net` → **10.x** IP? If it returns a public IP, fix DNS first.
2. TCP 443 to that IP.
3. `azcopy login status` (or the env auto-login) **in the same context** as the job.
4. Role assignment for that identity on the account/container.
5. Run [`scripts/Test-StorageAccess.ps1`](../scripts/Test-StorageAccess.ps1). It does 1–4 and a test write.
