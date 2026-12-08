#!/usr/bin/env bash
# Copy one wave to Archive tier with AzCopy and report failures.
# Usage: ./azcopy-archive-copy.sh <source-path> <https://account.blob.core.windows.net/container/prefix> [cap-mbps]
# Auth: either 'azcopy login --tenant-id <id>' first, or 'az login' + AZCOPY_AUTO_LOGIN_TYPE=AZCLI.
set -eo pipefail
SRC="$1"; DST="$2"; CAP="$3"
if [ -z "$SRC" ] || [ -z "$DST" ]; then echo "usage: $0 <source> <dest-url> [cap-mbps]"; exit 1; fi

if [ -z "$AZCOPY_AUTO_LOGIN_TYPE" ]; then
  azcopy login status >/dev/null 2>&1 || { echo "Not logged in. Run: azcopy login --tenant-id <tenant>  (or set AZCOPY_AUTO_LOGIN_TYPE=AZCLI)"; exit 1; }
fi

EXTRA=""
[ -n "$CAP" ] && EXTRA="--cap-mbps=$CAP"

echo "Source files: $(find "$SRC" -type f | wc -l)   bytes: $(du -sb "$SRC" | cut -f1)"
azcopy copy "$SRC" "$DST" --recursive --block-blob-tier=Archive --put-md5 \
  --overwrite=ifSourceNewer --log-level=WARNING --output-level=essential $EXTRA | tee copy-output.txt

JOB=$(grep -oE 'Job [0-9a-f-]{36}' copy-output.txt | head -1 | awk '{print $2}')
echo "Job: $JOB"
azcopy jobs show "$JOB"
FAILED=$(azcopy jobs show "$JOB" --with-status=Failed | grep -c 'Source:' || true)
echo "Failed transfers: $FAILED"
[ "$FAILED" -gt 0 ] && azcopy jobs show "$JOB" --with-status=Failed > "failed-$JOB.txt" && echo "List in failed-$JOB.txt; fix and run: azcopy jobs resume $JOB"
exit 0
