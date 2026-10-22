# Tasks: Portfolio Bills of Materials and Findings

**Input**: Design documents from `/specs/001-portfolio-bom-findings/`

**Prerequisites**: plan.md, spec.md, research.md, data-model.md, contracts/, quickstart.md

**Tests**: Included. The constitution requires failing tests before the behavior they describe, and the plan requires the quickstart integration cases.

**Organization**: Tasks are grouped by user story so each story can be implemented and tested on its own.

## Format: `[ID] [P?] [Story] Description`

- **[P]**: Can run in parallel (different files, no dependencies)
- **[Story]**: Which user story this task belongs to (e.g., US1, US2, US3)
- Include exact file paths in descriptions

## Path Conventions

- Single Zig executable at the repository root: `src/`, `tests/`, `build.zig`

## Phase 1: Setup (Shared Infrastructure)

**Purpose**: Zig 0.17 project, dependencies, and ignore rules

- [X] T001 Create `build.zig` and `build.zig.zon` for Zig 0.17.0 with `http.zig` (module `httpz`, commit pinned on fetch) and `zig-sqlite` tag `v0.5.0-3530400`
- [X] T002 Create the source tree from `specs/001-portfolio-bom-findings/plan.md`: `src/main.zig`, `src/app.zig`, `src/domain/`, `src/bom/`, `src/catalog/`, `src/store/`, `src/http/`, `tests/unit/`, `tests/integration/`, `tests/fixtures/`
- [X] T003 [P] Add `.gitignore` for `.zig-cache/`, `zig-out/`, `*.sqlite`, `.env`, and `depsig.sqlite`

---

## Phase 2: Foundational (Blocking Prerequisites)

**Purpose**: Shared types, schema, credentials, and the HTTP shell every story uses

**⚠️ CRITICAL**: No user story work can begin until this phase is complete

- [X] T004 Define shared domain enums in `src/domain/types.zig`: severity `critical|high|medium|low|unrated`; finding state `unset|in_triage|exploitable|false_positive|not_affected|resolved`; roles `operator|pipeline`; justifications `code_not_present|code_not_reachable|requires_configuration|requires_dependency|requires_environment|protected_by_compiler|protected_at_runtime|protected_at_perimeter|protected_by_mitigating_control`
- [X] T005 Create the SQLite schema in `src/store/migrate.zig` for ProjectVersion (`name` and `version` non-empty, unique pair, exactly one `is_current` per name), Component, Vulnerability, Finding (unique project version + component identity + vulnerability id), TriageHistory (append-only), and Credential (`token_hash` unique, `revoked` default false)
- [X] T006 Implement SHA-256 bearer checks and bootstrap from `DEPSIG_OPERATOR_TOKEN` when no credential exists in `src/http/auth.zig` and `src/store/sqlite.zig`. Store only the hash. Refuse a missing, unknown, or revoked token with `401` and no portfolio body
- [X] T007 Implement the JSON error envelope `{ "error": { "code", "message" } }` and route dispatch for `401`, `403`, `404`, `409`, `422` in `src/http/routes.zig`
- [X] T008 Wire `DEPSIG_DB` (default `./depsig.sqlite`) and `DEPSIG_LISTEN` (default `127.0.0.1:9999`) in `src/main.zig`, and refuse to start when the database has no credential and `DEPSIG_OPERATOR_TOKEN` is unset

**Checkpoint**: Foundation ready — user story implementation can now begin

---

## Phase 3: User Story 1 - Publish a bill of materials (Priority: P1) 🎯 MVP

**Goal**: An operator or pipeline can create a project version, publish a CycloneDX 1.5 or 1.6 JSON bill of materials, and read the collapsed component inventory. Invalid documents do not change inventory. Callers without a credential are refused.

**Independent Test**: Create `payments` `1.4.0`, publish a three-component bill of materials, read those components, publish a replacement, and confirm an invalid document leaves the inventory unchanged.

### Tests for User Story 1

- [X] T009 [P] [US1] Unit tests for canonical package-URL identity (`purl:` + `pkg:{type}/{namespace}/{name}@{version}`, type lowercased, qualifiers and subpath dropped, empty namespace is a single slash) and `gnv:` identity with U+001F separators in `tests/unit/identity.zig`
- [X] T010 [P] [US1] Unit tests for CycloneDX rejection (not JSON, wrong `bomFormat` or `specVersion`, missing `name` or `version`, purl without type or name, more than 20,000 components) and acceptance of an empty `components` array in `tests/unit/cyclonedx.zig`
- [X] T011 [US1] Integration test for create, publish, replace, invalid publish, unauthenticated refusal, and pipeline publish/read in `tests/integration/portfolio.zig` using `tests/fixtures/sample-bom.json` and `tests/fixtures/invalid-bom.json`

### Implementation for User Story 1

- [X] T012 [P] [US1] Implement package-URL canonicalization and `gnv:` identity in `src/domain/identity.zig`. Duplicate identities in one document collapse to the first entry
- [X] T013 [P] [US1] Parse CycloneDX JSON 1.5 and 1.6 in `src/bom/cyclonedx.zig`, including the internal mark `dependencytrack:internal:is-internal-component` (presence only; value ignored)
- [X] T014 [US1] Persist project versions and component replacement in `src/store/sqlite.zig`. First version of a name is current. `POST /v1/projects/{name}/versions/{version}/current` moves the marker. Deleting the current version promotes the most recently created remaining version
- [X] T015 [US1] Implement `POST /v1/projects`, `GET /v1/projects`, current-marker, delete, `PUT .../bom`, and `GET .../components` in `src/http/routes.zig` per `specs/001-portfolio-bom-findings/contracts/http-api.md`. A rejected bill of materials returns `422` `invalid_bom` and does not write

**Checkpoint**: User Story 1 works on its own

---

## Phase 4: User Story 2 - See known vulnerabilities (Priority: P2)

**Goal**: A loaded catalog produces one finding per project version, component, and vulnerability. Repeat analysis does not change that set. Records that share an alias are one vulnerability.

**Independent Test**: Load a catalog that affects `pkg:npm/left-pad@1.0.0`, read one high finding, run analysis again, and confirm the same vulnerability id and severity.

### Tests for User Story 2

- [X] T016 [P] [US2] Unit tests for semantic version order (pre-release less than the release, build metadata ignored) and ranges (`introduced` inclusive, `fixed` exclusive, missing bound means open) in `tests/unit/version.zig`
- [X] T017 [P] [US2] Unit tests for alias merge (display id is the smallest `CVE-` id, else the smallest id; aliases sorted) and score bands (≥9.0 critical, ≥7.0 high, ≥4.0 medium, ≥0.1 low, else unrated; score overrides a label) in `tests/unit/catalog.zig`
- [X] T018 [US2] Integration test for catalog load, one finding, identical second analysis, a component with no package URL and no CPE producing no finding, and two aliased records producing one finding in `tests/integration/findings.zig`

### Implementation for User Story 2

- [X] T019 [P] [US2] Implement semantic version comparison in `src/domain/version.zig`
- [X] T020 [P] [US2] Parse the catalog document in `src/catalog/document.zig` per `specs/001-portfolio-bom-findings/contracts/catalog-document.md`. Refuse the whole document on an unsupported constraint (`422` `invalid_catalog`) without replacing the stored catalog
- [X] T021 [US2] Implement alias merge, severity, and the desired finding set in `src/domain/catalog.zig` and `src/domain/analysis.zig`. Match a component when its package type, namespace, and name equal an affected package URL and its version is listed exactly or falls in a range, or when its CPE string equals a listed CPE
- [X] T022 [US2] Replace vulnerabilities and insert findings inside the catalog transaction in `src/store/sqlite.zig`. `PUT /v1/catalog` and `POST /v1/analysis` reconcile before responding. `GET .../findings` orders by `(vulnerability_id, component_identity)` ascending

**Checkpoint**: User Stories 1 and 2 both work

---

## Phase 5: User Story 3 - Keep a triage decision (Priority: P3)

**Goal**: An operator can set a finding's state. `not_affected` requires an allowed justification. `false_positive` requires a non-empty note. History is append-only. Republish keeps the decision. A pipeline cannot triage.

**Independent Test**: Mark a finding `not_affected` / `code_not_present`, publish the same bill of materials again, and confirm state and history. A pipeline triage attempt changes nothing.

### Tests for User Story 3

- [X] T023 [P] [US3] Unit tests for triage transitions in `tests/unit/triage.zig`: any state may move to any state; `not_affected` without a justification is refused; `false_positive` without a note is refused; a refusal writes nothing
- [X] T024 [US3] Integration test for triage, history, republish preservation, pipeline refusal, and a later bill of materials that drops the component also dropping the finding in `tests/integration/triage.zig`

### Implementation for User Story 3

- [X] T025 [US3] Implement transition checks in `src/domain/triage.zig`. Other states clear justification. Notes are optional except for `false_positive`
- [X] T026 [US3] Append `TriageHistory` (actor, time to the second, previous state, new state, justification, note) and preserve state, justification, note, and history when reconcile keeps a finding key in `src/store/sqlite.zig`. Delete history only when the finding row is deleted
- [X] T027 [US3] Implement `POST /v1/findings/{id}/triage` and `GET /v1/findings/{id}/history` in `src/http/routes.zig`. `422` does not append history. Pipeline receives `403`

**Checkpoint**: Triage survives republish

---

## Phase 6: User Story 4 - Refresh findings from a new catalog (Priority: P4)

**Goal**: Changing the catalog adds and drops findings for stored components without a new bill of materials. Triage on a finding that is still present is kept. An unsupported catalog does not replace the previous one.

**Independent Test**: Add a catalog record for a stored component and see a new finding. Remove it and see the finding disappear. An unsupported document leaves the previous finding in place.

### Tests for User Story 4

- [X] T028 [US4] Integration test for catalog-driven add, keep-triage on an unrelated catalog change, drop when the vulnerability is removed, and refusal of `tests/fixtures/unsupported-catalog.json` in `tests/integration/catalog_refresh.zig`

### Implementation for User Story 4

- [X] T029 [US4] On catalog replace, reconcile every project version in one transaction in `src/store/sqlite.zig`: delete findings whose keys are no longer desired, update severity and aliases on keys that remain, insert missing keys at state `unset`. A component that leaves and later returns starts a new unset finding
- [X] T030 [US4] Keep `PUT /v1/catalog` atomic in `src/http/routes.zig` so a `422` leaves both the previous catalog and the previous findings unchanged

**Checkpoint**: Continuous catalog refresh works without republishing

---

## Phase 7: Polish & Cross-Cutting Concerns

**Purpose**: Credentials, fixtures, and the quickstart check

- [X] T031 [P] Implement `POST /v1/credentials` (plaintext token returned once) and `DELETE /v1/credentials/{id}` in `src/http/routes.zig`. Revoking the last non-revoked operator returns `409`. A pipeline cannot create or revoke credentials
- [X] T032 [P] Add fixtures `tests/fixtures/sample-bom.json`, `tests/fixtures/sample-catalog.json`, `tests/fixtures/invalid-bom.json`, and `tests/fixtures/unsupported-catalog.json` as described in `specs/001-portfolio-bom-findings/quickstart.md`
- [X] T033 Run `zig build test` and fix failures until the quickstart cases pass

---

## Dependencies & Execution Order

### Phase Dependencies

- **Setup (Phase 1)**: No dependencies
- **Foundational (Phase 2)**: Depends on Setup — blocks all user stories
- **User Stories (Phase 3+)**: Depend on Foundational. Implement in order P1 → P2 → P3 → P4 because later stories extend the same store and routes
- **Polish (Phase 7)**: Depends on the stories it hardens; credential routes can land with the foundation but are verified here

### User Story Dependencies

- **User Story 1 (P1)**: After Foundational. No dependency on other stories
- **User Story 2 (P2)**: After Foundational. Uses US1 inventory
- **User Story 3 (P3)**: After US2 findings exist to triage
- **User Story 4 (P4)**: After US2 reconcile. Confirms triage from US3 survives a catalog edit

### Parallel Opportunities

- T003 can run beside T001–T002
- T009 and T010 can run together
- T012 and T013 can run together
- T016 and T017 can run together
- T019 and T020 can run together
- T023 can run beside other US3 test writing
- T031 and T032 can run together

---

## Parallel Example: User Story 1

```bash
# Tests together:
tests/unit/identity.zig
tests/unit/cyclonedx.zig

# Parsers together:
src/domain/identity.zig
src/bom/cyclonedx.zig
```

---

## Implementation Strategy

### MVP First (User Story 1 Only)

1. Complete Phase 1: Setup
2. Complete Phase 2: Foundational
3. Complete Phase 3: User Story 1
4. Stop and run the portfolio integration test

### Incremental Delivery

1. Setup + Foundational
2. User Story 1 → inventory publish
3. User Story 2 → findings
4. User Story 3 → durable triage
5. User Story 4 → catalog refresh
6. Polish → `zig build test` matches `quickstart.md`

### Parallel Team Strategy

One implementer should stay sequential: the store and the route file are shared. Unit-test files and the pure domain modules can be written in parallel.

---

## Notes

- Tests are required by `.specify/memory/constitution.md` principle V
- Domain modules must not import `httpz` or `sqlite`
- Commit after each phase if the user asks for commits
- Task count: 33
