# Implementation Plan: Portfolio Bills of Materials and Findings

**Branch**: `001-portfolio-bom-findings` | **Date**: 2026-10-21 | **Spec**: [spec.md](spec.md)

**Input**: Feature specification from `/specs/001-portfolio-bom-findings/spec.md`

## Summary

depsig's first slice is a single Zig process that stores project versions,
replaces their component inventory from a CycloneDX JSON bill of materials,
and reconciles findings against a local vulnerability catalog. Triage is an
append-only history that reconcile preserves while the component and the
vulnerability remain. Pipelines publish and read with a bearer token.
Operators also create projects, load the catalog, and record triage.

The matching rules are a pure function of inventory plus catalog. SQLite and
HTTP sit outside that function. Research choices are in [research.md](research.md).

## Technical Context

**Language/Version**: Zig 0.17.0

**Primary Dependencies**: `http.zig` (HTTP/1.1, module `httpz`) pinned by
commit on first fetch; `zig-sqlite` tag `v0.5.0-3530400` with SQLite linked
statically; `std.json` for CycloneDX and catalog documents. No other
libraries.

**Storage**: One SQLite file (`DEPSIG_DB`, default `./depsig.sqlite`)

**Testing**: `zig build test` (in-module unit tests plus integration tests
that call the HTTP handler against a temporary database)

**Target Platform**: Linux x86_64 server process. The same sources should
build anywhere Zig 0.17.0 and the SQLite amalgamation build. TLS is left to
a reverse proxy.

**Project Type**: web service, one binary, no browser client

**Performance Goals**: A 500-component publish returns the new inventory in
the same request, comfortably inside the 2-minute operator budget. Catalog
load reconciles 50 project versions / 10,000 components inside 1 minute on
local disk (SC-002).

**Constraints**: No outbound network during parse, match, or triage.
Analysis of unchanged inputs is deterministic. Domain package imports neither
`httpz` nor `sqlite`. Tokens are stored only as SHA-256. Not wire-compatible
with Dependency-Track.

**Scale/Scope**: One organization, one process, the portfolio loop only.
Policy, notifications, feed sync, UI, and external analyzers are later
features.

## Constitution Check

*GATE: Must pass before Phase 0 research. Re-check after Phase 1 design.*

| Principle | Gate | Result |
| --- | --- | --- |
| I. CycloneDX-Native Inventory | Reject non-CycloneDX before write. Identity is package URL, else group/name/version. | Pass. [cyclonedx-ingest.md](contracts/cyclonedx-ingest.md) and the Component identity rules. |
| II. Reproducible Project Analysis | Match at project-version scope against a local catalog. No live advisory calls. Internal components are not sent out. | Pass. Reconcile is in-process and pure. This slice has no external client. |
| III. API-First Operation | Every operator and pipeline action is on the documented interface. | Pass. [http-api.md](contracts/http-api.md). No UI in this feature. |
| IV. Durable Finding Audit | Justification required for not-affected and false-positive. History append-only. Triage kept across republish. | Pass. Finding reconcile updates severity only; history has no update route. |
| V. Test-First Behavior | Failing tests precede the implementation that satisfies them. Integration covers the contract and publish → triage. | Pass. [quickstart.md](quickstart.md) lists the integration cases. Tasks must land those tests before production code for each story. |
| Single Zig artifact | One binary. Persistence and HTTP behind boundaries. | Pass. `src/domain/` has no I/O imports. SQLite is statically linked. |
| No false compatibility claim | Do not imitate Dependency-Track URLs. | Pass. Routes are `/v1/...` under depsig. |
| Secrets | Tokens from the environment or the credential route, never the repo. | Pass. Hash at rest. Bootstrap via `DEPSIG_OPERATOR_TOKEN`. |

Post-design re-check: the data model, contracts, and module split introduce
no gate exceptions. Complexity Tracking stays empty.

## Project Structure

### Documentation (this feature)

```text
specs/001-portfolio-bom-findings/
├── plan.md
├── research.md
├── data-model.md
├── quickstart.md
├── contracts/
│   ├── http-api.md
│   ├── cyclonedx-ingest.md
│   └── catalog-document.md
└── tasks.md              # created later by /speckit-tasks
```

### Source Code (repository root)

```text
build.zig
build.zig.zon
src/
├── main.zig                 # process entry: env, open db, listen
├── app.zig                  # wires store + http to domain
├── domain/
│   ├── identity.zig         # canonical package URL and gnv identity
│   ├── version.zig          # semantic version order
│   ├── catalog.zig          # alias merge, severity bands
│   ├── analysis.zig         # desired finding set for one project version
│   └── triage.zig           # allowed transitions
├── bom/
│   └── cyclonedx.zig        # JSON → component list or rejection
├── catalog/
│   └── document.zig         # JSON → vulnerability list or rejection
├── store/
│   ├── repo.zig             # persistence operations the app needs
│   ├── sqlite.zig           # SQLite implementation
│   └── migrate.zig          # schema creation
└── http/
    ├── server.zig           # httpz handler
    ├── auth.zig             # bearer parse, role check
    └── routes.zig           # /v1 routes

tests/
├── unit/                    # domain cases with no disk or sockets
├── integration/             # HTTP cases from quickstart.md
└── fixtures/
```

**Structure Decision**: One Zig executable. `src/domain/` is the test-first
core and imports only the standard library. `src/bom/` and `src/catalog/`
turn documents into domain values and also stay free of SQLite and httpz.
`src/store/` and `src/http/` are the edges. `src/app.zig` is the only place
that sequences "validate, then commit inventory and reconcile."

## Complexity Tracking

No constitution violations. This section is intentionally empty.
