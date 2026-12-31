# Changelog

All notable changes to this package are documented in this file.
The format follows Keep a Changelog, and versions follow semantic versioning.

## [Unreleased]

## [0.1.0] - 2026-12-31

### Added

- CLI scaffolding that generates a new application skeleton in pure
  Blood: package manifest, entry point, routes, pages, environment
  example, tests, and README.
- Three templates: `minimal`, `api` (model and JSON handlers), and
  `full` (config, middleware, layout pages, static assets).
- App-name validation with a path-traversal guard, safe relative
  paths for every generated file, and refusal to overwrite a
  non-empty target directory.
- `--dry-run` planning that prints the full file list and writes
  nothing, plus `--dir`, `--list-templates`, `--help`, and
  `--version`.

Tested with Blood toolchain 0.0.28.
