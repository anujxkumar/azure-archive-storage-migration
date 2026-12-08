<#
.SYNOPSIS
  Count and size blobs per access tier (optionally under a prefix) to verify a wave and estimate cost.
.EXAMPLE
  .\Get-ArchiveInventory.ps1 -StorageAccount starchive001 -Container archive-projects -Prefix ProjectsA
.NOTES
  For millions of blobs, prefer Blob Inventory (storage account → Blob inventory) and query the CSV/Parquet output.
#>
param(
    [Parameter(Mandatory)] [string] $StorageAccount,
    [Parameter(Mandatory)] [string] $Container,
    [string] $Prefix = ''
)
$ctx = New-AzStorageContext -StorageAccountName $StorageAccount -UseConnectedAccount
$stats = @{}
$token = $null
do {
    $page = Get-AzStorageBlob -Context $ctx -Container $Container -Prefix $Prefix -MaxCount 5000 -ContinuationToken $token
    foreach ($b in $page) {
        $tier = if ($b.AccessTier) { "$($b.AccessTier)" } else { 'Unknown' }
        if (-not $stats[$tier]) { $stats[$tier] = [pscustomobject]@{ Tier = $tier; Blobs = 0; Bytes = [int64]0 } }
        $stats[$tier].Blobs++
        $stats[$tier].Bytes += $b.Length
    }
    $token = if ($page.Count) { $page[-1].ContinuationToken } else { $null }
} while ($token)
$stats.Values | Select-Object Tier, Blobs, @{n='SizeGB';e={[math]::Round($_.Bytes / 1GB, 2)}}, @{n='SizeTB';e={[math]::Round($_.Bytes / 1TB, 3)}} | Format-Table -AutoSize
