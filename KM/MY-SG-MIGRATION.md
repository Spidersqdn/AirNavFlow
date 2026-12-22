# Malaysia & Singapore pack (MS)
 
MS is the two-character internal pack code; the published map files use MY-SG.
Planning/reference only; verify official AIP/NOTAM. Garmin topo remains its existing shared embedded SEA overview, not PMTiles.
 
## Deployment order
1. Merge the MapData and TerrainData combined-coverage PRs. Dispatch `MY-SG` in each repo, check the live Range validation and reported sizes.
2. Merge this PR only after both PMTiles endpoints are healthy. The deployment builds one database and one Garmin payload from reviewed MY and SG sources. It preserves source dates and WSR6 approximation. The app's legacy MY/SG entries and chart endpoints remain available for rollback in this stage.
3. In AirNavFlow select Malaysia & Singapore, download the combined database, OSM and terrain. Verify Malaysia (both land areas), Singapore, airport and chart coverage, and offline use. MY/SG legacy layers are not displayed with MS.
4. On updated Garmin PRG/IQ refresh pack list and sync Malaysia & Singapore. If two legacy slots were present, installing MS preserves the other slot unless it is MY or SG; the replaced legacy slot is cleared only after successful sync and storing the new slot metadata. Verify HSI/map and storage on device; no PMTiles are downloaded to the watch.
5. Only after validation, retire old MY/SG map release assets and old selector entries in a follow-up PR. Do not remove the individual source databases or charts.
 
The combined pack is not a claim of complete/current aeronautical data. Seven known mirrored zones are collapsed only after matching geometry/type/limits; a changed mirrored record blocks the merge build pending review.

## Retirement
After verified MS use, the latest PWA and Garmin catalogues list only MS. Older MY/SG preferences map to MS; old offline caches remain untouched, so download MS explicitly before travelling offline. Legacy archive imports are rejected rather than relabeled as complete coverage. Individual chart and database source URLs are retained for the combined pack and older clients. Old separate PMTiles URLs will no longer be served after map repository retirement.
