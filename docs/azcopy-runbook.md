# AzCopy runbook

## 1. Login (pick one)
~~~bash
# Interactive / device code, pinned to the right tenant
azcopy login --tenant-id <tenant-id>

# Reuse the Azure CLI sign-in (no separate AzCopy login; good for long jobs)
az login --tenant <tenant-id>
export AZCOPY_AUTO_LOGIN_TYPE=AZCLI

# Managed identity on an Azure VM used as the copy host
export AZCOPY_AUTO_LOGIN_TYPE=MSI
~~~
Windows PowerShell equivalent: `$env:AZCOPY_AUTO_LOGIN_TYPE = 'AZCLI'`.

## 2. Test
~~~bash
azcopy list "https://<account>.blob.core.windows.net/<container>" --running-tally
~~~

## 3. Copy a wave straight to Archive
~~~bash
azcopy copy "/mnt/share/ProjectsA" "https://<account>.blob.core.windows.net/archive-projects/ProjectsA" \
  --recursive --block-blob-tier=Archive --put-md5 --overwrite=ifSourceNewer \
  --log-level=WARNING --output-level=essential
~~~
Windows source: `"\\fileserver\share\ProjectsA"` or `"D:\Data\ProjectsA\*"`.

## 4. Watch, resume, report
~~~bash
azcopy jobs list
azcopy jobs show <job-id>
azcopy jobs show <job-id> --with-status=Failed      # list failed transfers
azcopy jobs resume <job-id>                         # continue after interruption
~~~
Logs and plan files: `~/.azcopy` (Linux) or `%USERPROFILE%\.azcopy` (Windows); move with `AZCOPY_LOG_LOCATION` / `AZCOPY_JOB_PLAN_LOCATION` to a big disk.

## 5. Tuning
| Setting | Use |
|---|---|
| `AZCOPY_CONCURRENCY_VALUE` | More parallel connections (default is auto); raise for many small files |
| `AZCOPY_BUFFER_GB` | Memory for buffers on big hosts |
| `--cap-mbps` | Throttle during business hours |
| `azcopy benchmark` | Measure before the real run |

## 6. Verify
Source count/bytes vs `scripts/Get-ArchiveInventory.ps1 -Container archive-projects -Prefix ProjectsA`; job summary shows 0 failed. Record job ID, counts and sign-off in the wave log.
