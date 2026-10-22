# Research: Portfolio Bills of Materials and Findings

## Language and toolchain

- **Decision**: Zig 0.17.0, the stable release as of 2026-10-01.
- **Rationale**: depsig is a Zig replica. 0.17.0 is the current stable
  toolchain, and the libraries below publish a 0.17 line. Pin the compiler
  in `build.zig.zon` (`minimum_zig_version`) so a newer dev build is not
  required.
- **Alternatives considered**: Zig master (moves too fast for a product
  spec). Zig 0.16 (superseded; http.zig and zig-sqlite are on 0.17).

## HTTP server

- **Decision**: `http.zig` (`httpz`) from `karlseguin/http.zig`, `master`
  branch, which targets Zig 0.17.0. The first implementation run records the
  fetched commit in `build.zig.zon` and does not track a floating branch
  after that.
- **Rationale**: HTTP/1.1 server with a small handler type. The domain
  package never imports it. A reverse proxy can terminate TLS later; this
  slice listens in cleartext on a configured address, default
  `127.0.0.1:9999`.
- **Alternatives considered**: `std.http` (still a weak server API). Tokamak
  (bundles http.zig plus dependency injection and OpenAPI; extra framework
  the constitution does not require).

## Storage

- **Decision**: SQLite, linked statically through `nDimensional/zig-sqlite`
  tag `v0.5.0-3530400` (built for Zig 0.17.0). One database file, path from
  `DEPSIG_DB` (default `./depsig.sqlite`).
- **Rationale**: One deployable binary plus a data file. Transactions give
  the "last fully accepted document" rule: a bill of materials or a catalog
  is validated fully, then inventory, catalog, and finding reconciliation
  commit together or not at all. Repository calls live in `src/store/`.
  Domain types do not mention SQLite.
- **Alternatives considered**: Postgres (right for a later multi-instance
  replica, unnecessary for one process and 10,000 components). A hand-rolled
  file store (no transactions around publish plus reconcile).

## Bill of materials parser

- **Decision**: Parse CycloneDX JSON with `std.json`. Accept only
  `bomFormat = "CycloneDX"` and `specVersion` `1.5` or `1.6`. Read
  `components[]` for `name`, `version`, `group`, `purl`, `cpe`, and the
  property `dependencytrack:internal:is-internal-component` (presence marks
  the component internal). Reject the document if any component lacks `name`
  or `version`, if the component count exceeds 20,000, or if the JSON is
  not that shape.
- **Rationale**: No maintained CycloneDX library exists for Zig 0.17. The
  fields this feature needs are a small, testable subset. Invalid documents
  fail before any write.
- **Alternatives considered**: Shelling out to a Java CycloneDX tool (breaks
  the single Zig artifact). Accepting XML in this slice (spec excludes it).

## Catalog document

- **Decision**: Operators load one JSON document, not raw NVD feeds. Each
  record has an id, aliases, a severity label and/or a 0–10 score, affected
  package URLs with an explicit version list and/or `introduced`/`fixed`
  ranges, and an optional CPE list. Import refuses the whole document on
  any unsupported constraint. There is no outbound HTTP in import or
  analysis.
- **Rationale**: OSV, GHSA, and NVD can be reduced to this document by a
  later fetch feature. This slice only needs deterministic local matching.
  Exact versions compare as strings. Ranges use semantic version precedence
  (`major.minor.patch`, pre-release less than the release). A bound that is
  not a semantic version, or a range event other than introduced/fixed,
  refuses the load. CPE match is exact string equality.
- **Alternatives considered**: Embedding the full OSV schema and every
  ecosystem's version order (large, and the spec already limits constraints).
  Live calls to OSV or NVD during analysis (forbidden by the constitution).

## Vulnerability identity

- **Decision**: Records that share an id or alias form one vulnerability.
  The displayed identifier is the lexicographically smallest id that starts
  with `CVE-` if any exist, otherwise the lexicographically smallest id.
  Every other id in the set is an alias, sorted. Matching and findings use
  that displayed identifier.
- **Rationale**: SC-003 requires repeat runs to agree. A written rule beats
  "whichever record was loaded last."
- **Alternatives considered**: Always keep the first record's id (depends on
  document order). One finding per catalog record (violates FR-015).

## Analysis execution

- **Decision**: In-process, synchronous, no job queue. Publishing a bill of
  materials reconciles that project version before the response. Loading a
  catalog reconciles every project version before the response. A separate
  re-run call repeats the same function for tests and operators.
- **Rationale**: The scale target is 50 project versions and 10,000
  components in under a minute. Index catalog records by package type,
  namespace, and name, and by CPE. A component probes those indexes only.
  Dependency-Track v5's durable workflow engine is a later feature; this
  slice has one process.
- **Alternatives considered**: A background worker (findings would lag the
  response, and nothing else needs durability yet). Per-component analysis
  (the constitution requires project-version scope).

## Finding lifetime

- **Decision**: A finding's key is project version + component identity +
  vulnerability identifier. Reconcile keeps the row, state, justification,
  note, and history when the key is still desired, and updates severity and
  aliases from the catalog. Keys that are no longer desired are deleted with
  their history. A component that leaves and later returns starts a new
  unset finding.
- **Rationale**: FR-023 keeps triage while the pair remains. FR-024 drops
  findings that no longer apply. FR-022 forbids editing history only while
  the finding exists.
- **Alternatives considered**: Soft-delete forever (the spec says the finding
  is no longer listed, and resurrection is unspecified). Rewriting history
  in place (forbidden).

## Credentials

- **Decision**: Bearer tokens. Store only SHA-256 of the token. Compare in
  constant time. Roles are `operator` and `pipeline`. If the database has
  no credentials, the process refuses to start unless `DEPSIG_OPERATOR_TOKEN`
  is set, then stores that token's hash. Creating a credential returns the
  plaintext once. Revocation is a flag checked on every request.
- **Rationale**: Secrets stay out of the repository and out of the database
  in recoverable form. One operator token is enough to bootstrap pipeline
  tokens through the interface.
- **Alternatives considered**: Username and password sessions (worse for
  pipelines). Storing plaintext tokens (violates the secret rule in spirit).

## What this plan deliberately does not decide

Feed sync, a browser UI, policy, notifications, EPSS, VEX/VDR, hierarchies,
external analyzers, and a Dependency-Track-compatible URL layout stay out of
this feature. The HTTP contract is depsig's own `/v1` interface.
