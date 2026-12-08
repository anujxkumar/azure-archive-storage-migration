# Private endpoint DNS across two regions and on-prem

## The rule
Clients must resolve `<account>.blob.core.windows.net` → CNAME `<account>.privatelink.blob.core.windows.net` → **private IP**. Azure public DNS returns the CNAME; something must then answer the **privatelink** zone with the private IP.

## Design
~~~text
Region A hub VNet ── Private DNS zone privatelink.blob.core.windows.net (linked)
      │                └ A record: <account> → 10.10.5.4 (from the private endpoint's DNS zone group)
      │  DNS Private Resolver (inbound endpoint 10.10.0.4)
Region B hub VNet ── same Private DNS zone linked (zones are global; link every VNet that resolves)
      │  DNS Private Resolver (inbound endpoint 10.20.0.4)
On-prem DNS ── conditional forwarder: blob.core.windows.net → 10.10.0.4, 10.20.0.4
~~~
- **One** private DNS zone per privatelink namespace, linked to every hub/spoke VNet that needs it (or to hubs whose resolvers serve the spokes).
- On-prem: forward the **public** zone (`blob.core.windows.net`), not only `privatelink...`, so the CNAME chain is resolved by Azure.
- Spokes using custom DNS (e.g. DCs) → DCs forward to the resolver inbound IPs (or Azure DNS 168.63.129.16 from inside Azure).
- If regions must stay isolated (data residency), keep separate accounts/endpoints per region; DNS still needs each name to resolve to its own region's endpoint.

## Common failures
| Symptom | Cause |
|---|---|
| Resolves to public IP from region B | Zone not linked to region B VNets, or B's DNS servers don't forward to a resolver that sees the zone |
| Resolves fine in Azure, public from on-prem | No conditional forwarder, or forwarder points at a DC that uses public DNS |
| Two A records / wrong IP | Two private DNS zones with the same name in different subscriptions; consolidate |
| NXDOMAIN for the privatelink name | Private endpoint created without DNS zone group; add the A record or the zone group |

Test: `Resolve-DnsName <account>.blob.core.windows.net -Server <dns-server>` from each network.
