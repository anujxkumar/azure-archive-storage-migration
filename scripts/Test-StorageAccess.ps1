<#
.SYNOPSIS
  Pre-flight from the copy host: DNS (private endpoint?), TCP 443, your data-plane role, and a test write/delete.
.NOTES
  Connect-AzAccount -Tenant <tenant-id> (as the identity that will run AzCopy). Az.Storage, Az.Resources.
.EXAMPLE
  .\Test-StorageAccess.ps1 -StorageAccount starchive001 -Container archive-projects
#>
param(
    [Parameter(Mandatory)] [string] $StorageAccount,
    [Parameter(Mandatory)] [string] $Container,
    [string] $DnsServer
)
$host1 = "$StorageAccount.blob.core.windows.net"
$r = [System.Collections.Generic.List[object]]::new()
function Add($c, $ok, $v, $n = '') { $r.Add([pscustomobject]@{ Check = $c; Result = if ($ok) { 'PASS' } else { 'FAIL' }; Value = $v; Note = $n }) }

$dnsArgs = @{ Name = $host1; ErrorAction = 'SilentlyContinue' }
if ($DnsServer) { $dnsArgs.Server = $DnsServer }
$dns = Resolve-DnsName @dnsArgs
$cname = ($dns | Where-Object Type -eq 'CNAME').NameHost -join ' > '
$ip = ($dns | Where-Object { $_.Type -eq 'A' }).IPAddress | Select-Object -First 1
$private = $ip -match '^(10\.|172\.(1[6-9]|2\d|3[01])\.|192\.168\.)'
Add 'DNS -> private IP' $private "$ip  ($cname)" 'Public IP here = DNS/forwarder problem'

$tcp = Test-NetConnection -ComputerName $host1 -Port 443 -WarningAction SilentlyContinue
Add 'TCP 443' $tcp.TcpTestSucceeded $tcp.RemoteAddress

$ctxAz = Get-AzContext
$sa = Get-AzStorageAccount | Where-Object StorageAccountName -eq $StorageAccount
if ($sa) {
    Add 'Public network access' $true $sa.PublicNetworkAccess 'Disabled is expected with private endpoints'
    $me = $ctxAz.Account.Id
    $oid = try { (Get-AzADUser -UserPrincipalName $me -ErrorAction Stop).Id } catch { (Get-AzADServicePrincipal -ApplicationId $me -ErrorAction SilentlyContinue).Id }
    $roles = Get-AzRoleAssignment -ObjectId $oid -ErrorAction SilentlyContinue | Where-Object { $sa.Id -like "$($_.Scope)*" -or $_.Scope -like "$($sa.Id)*" } | Where-Object RoleDefinitionName -match 'Storage Blob Data'
    Add 'Data-plane role' ([bool]$roles) (($roles.RoleDefinitionName | Select-Object -Unique) -join ', ') 'Need Storage Blob Data Contributor (Owner/Contributor is not enough)'
} else { Add 'Account visible in this subscription' $false $StorageAccount 'Set-AzContext to the right subscription' }

try {
    $ctx = New-AzStorageContext -StorageAccountName $StorageAccount -UseConnectedAccount
    $tmp = New-TemporaryFile; 'preflight' | Set-Content $tmp
    $name = 'preflight/' + [guid]::NewGuid() + '.txt'
    Set-AzStorageBlobContent -Context $ctx -Container $Container -File $tmp -Blob $name -Force -ErrorAction Stop | Out-Null
    Remove-AzStorageBlob -Context $ctx -Container $Container -Blob $name -ErrorAction Stop
    Add 'Test write + delete' $true $name
    Remove-Item $tmp
} catch { Add 'Test write + delete' $false $_.Exception.Message 'See docs/azcopy-auth-troubleshooting.md' }

$r | Format-Table -AutoSize -Wrap
