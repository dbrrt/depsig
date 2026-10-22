# Quickstart: Portfolio Bills of Materials and Findings

Validation guide for `001-portfolio-bom-findings`. Implementation lives in
the repository root described in [plan.md](plan.md). Contracts:

- [http-api.md](contracts/http-api.md)
- [cyclonedx-ingest.md](contracts/cyclonedx-ingest.md)
- [catalog-document.md](contracts/catalog-document.md)

## Prerequisites

- Zig 0.17.0 on `PATH` (`zig version` prints `0.17.0`).
- No database server. The process creates a SQLite file.
- Fixtures, added with the tests:
  - `tests/fixtures/sample-bom.json` — CycloneDX 1.6 with `pkg:npm/left-pad@1.0.0`.
  - `tests/fixtures/sample-catalog.json` — one record that affects that package at `1.0.0` with severity high.
  - `tests/fixtures/invalid-bom.json` — JSON that is not CycloneDX.
  - `tests/fixtures/unsupported-catalog.json` — a range bound that is not a semantic version.

## Automated check

From the repository root:

```bash
zig build test
```

Expected: unit tests cover identity, semantic version ranges, alias merge,
and triage refusal. Integration tests load the HTTP handler against a
temporary database and cover, in order:

1. A request with no token is refused and returns no project list.
2. An operator token creates `payments` `1.4.0`, publishes `sample-bom.json`,
   and reads back one component.
3. Publishing `invalid-bom.json` is refused and the component list is unchanged.
4. Loading `sample-catalog.json` produces one high finding for `left-pad`.
5. `POST /v1/analysis` returns the same finding id, vulnerability id, and severity.
6. Triage to `not_affected` / `code_not_present` appends one history row.
   Publishing `sample-bom.json` again keeps that state and history.
7. A pipeline token can publish and read, and is refused on triage, catalog
   load, and delete.
8. Loading `unsupported-catalog.json` is refused and the finding from step 4
   is still listed.
9. A catalog that does not mention `left-pad` drops that finding.

`zig build test` is the acceptance check for this feature. It must pass
before the feature is called done.

## Manual check

```bash
export DEPSIG_DB=/tmp/depsig.sqlite
export DEPSIG_OPERATOR_TOKEN='operator-token-for-local-run'
export DEPSIG_LISTEN=127.0.0.1:9999
rm -f "$DEPSIG_DB"
zig build run
```

In another shell, using the routes in [http-api.md](contracts/http-api.md):

1. Create the project version with the operator token.
2. Create a pipeline credential and capture the one-time token.
3. Publish `tests/fixtures/sample-bom.json` with the pipeline token.
4. Load `tests/fixtures/sample-catalog.json` with the operator token.
5. Read findings with the pipeline token and confirm one high finding.
6. Triage it with the operator token, publish the same bill of materials
   again, and confirm the state is still `not_affected`.

Expected timings from the spec, checked with the fixture generator the
tests add (500 components; 50 project versions totaling 10,000 components):
inventory visible on the publish response, and the new finding visible on
the catalog response, both well inside the spec's limits on a local disk.

## Import a manifest from the console

`depsig import` reads a manifest and prints CycloneDX JSON. It does not open
the database.

```bash
zig build run -- import package.json
zig build run -- import - < package.json
just import package.json
```

`-` reads stdin. The accepted files are the same set as
`PUT /v1/projects/{name}/versions/{version}/bom`.

## Out of scope for this check

No browser, no live NVD or OSV download, no Dependency-Track URL compatibility.
