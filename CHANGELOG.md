# Changelog

All notable changes to this project will be documented in this file.

## [0.2.0]

### Added
- Plugin packages are stored in the database and served by `/api/plugins/{name}/download`, so the archive contains the plugin's real files instead of a manifest-only stub
- Download button on the marketplace page in `site/index.html`

### Changed
- Importing a plugin zips its directory (excluding caches and runtime folders) into the package blob
- Downloads fall back to a manifest-only archive for versions that were imported before packages were stored

### Tests
- Added coverage that the downloaded archive contains the stored plugin files