# flyxmesh backup metadata

Full backup metadata for [iabap/flyxmesh](https://github.com/iabap/flyxmesh),
captured 2026-12-20 (UTC).

- `manifest.json` - source refs, HEAD, release/asset counts, verification status
- `SHA256SUMS` - SHA-256 of all 175 release assets (verified against GitHub)
- `metadata/` - GitHub API metadata: repository, releases (with bodies and asset
  digests), branches, tags, contributors, issues/comments (0 at capture time)
- `asset_urls.json` - original asset download URLs

The original git history (all branches and tags) is pushed as-is to `main`,
`gh-pages` and the original tags. All 37 releases and 175 assets are restored
in this repository's Releases.

## Docker images

The `docker-backup-2026-12-20` release stores full multi-arch OCI archives of the
GHCR images `flyx-panel-frontend`, `flyx-panel-backend`, `flyx-agent` (tags
`latest`, `3.12.0`, `3.12.1`, `3.12.2`), plus `docker-manifest.json`,
`DOCKER-SHA256SUMS`, original index JSONs (`docker-indexes/`) and the
`docker-indexes-and-attestations.tar.gz` metadata archive.
