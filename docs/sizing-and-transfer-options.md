# Sizing and transfer options

## Time on the wire (ideal, before overhead)
| Data | 100 Mbps | 500 Mbps | 1 Gbps | 10 Gbps |
|---|---|---|---|---|
| 10 TB | ~9.3 days | ~1.9 days | ~22 h | ~2.2 h |
| 50 TB | ~46 days | ~9.3 days | ~4.6 days | ~11 h |
| 220 TB | ~204 days | ~41 days | ~20 days | ~2 days |
Real throughput is usually 60–80% of the link, and small files cut it further.

## Options
| Option | When |
|---|---|
| AzCopy over ExpressRoute / VPN to the private endpoint | Bandwidth gives an acceptable timeline; data must stay on private paths |
| AzCopy over the internet to a public endpoint (restricted by firewall IP rules) | No private connectivity; policy allows |
| **Azure Data Box** (offline appliance) | Tens to hundreds of TB with limited bandwidth; then AzCopy for deltas |
| Azure File Sync / Storage Mover | Ongoing sync from file servers, not a one-off archive move |

## Archive tier rules to agree with the data owner
- Data is **offline**: reading needs **rehydration** to Hot/Cool (standard priority can take up to ~15 hours; high priority is faster and costs more).
- **Early deletion**: data deleted or moved out of Archive before **180 days** is charged for the remainder.
- Per-operation and per-GB retrieval charges; many small files cost more to write and to read back. Consider zipping/tarring folders of tiny files.
- Archive isn't available for all redundancy types/regions; check before choosing ZRS/GZRS.
