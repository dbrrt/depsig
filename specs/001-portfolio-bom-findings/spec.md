# Feature Specification: Portfolio Bills of Materials and Findings

**Feature Branch**: `001-portfolio-bom-findings`

**Created**: 2026-10-21

**Status**: Draft

**Input**: User description: "Prepare a replica of Dependency-Track. This feature is the first slice: a portfolio of project versions, CycloneDX bills of materials, findings from a local vulnerability catalog, and triage that survives republish."

## User Scenarios & Testing *(mandatory)*

### User Story 1 - Publish a bill of materials (Priority: P1)

An operator registers a named project version and publishes a CycloneDX bill of
materials for it. The operator can then list every component that bill
contains. A pipeline can publish and read the same inventory with its own
credential. Someone without a credential learns nothing about the portfolio.

**Why this priority**: Without an inventory there is nothing to analyze. This
slice is already useful as a portfolio of what each release contains.

**Independent Test**: Create a project version, publish a bill of materials
that lists known components, and read those components back. Repeat the read
with no credential and confirm refusal.

**Acceptance Scenarios**:

1. **Given** no project named `payments` at version `1.4.0`, **When** an
   operator creates that project version and publishes a valid bill of
   materials listing three components, **Then** a reader sees exactly those
   three components with their names, versions, and any package URL or CPE
   that was present.
2. **Given** that project version already has an inventory, **When** the
   operator publishes a new valid bill of materials listing two different
   components, **Then** the reader sees only those two components.
3. **Given** an existing inventory, **When** a caller publishes a document
   that is not a CycloneDX JSON bill of materials of version 1.5 or 1.6,
   **Then** the publish is refused with a reason and the stored inventory is
   unchanged.
4. **Given** no credential, **When** a caller tries to list projects, read
   components, or publish a bill of materials, **Then** the call is refused
   and no portfolio data is returned.
5. **Given** a pipeline credential, **When** the pipeline publishes a valid
   bill of materials and then reads the inventory, **Then** both actions
   succeed.

---

### User Story 2 - See known vulnerabilities (Priority: P2)

After a vulnerability catalog is loaded, each project version shows a finding
for every inventoried component the catalog says is affected. Running the
check again, with no change to the inventory or the catalog, does not add,
drop, or relabel findings.

**Why this priority**: Matching a bill of materials to known vulnerabilities
is the core reason to keep the inventory.

**Independent Test**: Load a catalog that affects one component in a published
bill of materials, read the findings, and read them again. The two reads
match.

**Acceptance Scenarios**:

1. **Given** a project version whose inventory contains `pkg:npm/left-pad@1.0.0`
   and a catalog record that affects that package at version `1.0.0`,
   **When** analysis runs, **Then** the project version shows one finding
   naming that component, the vulnerability identifier, and a severity of
   critical, high, medium, low, or unrated.
2. **Given** the same inventory and catalog, **When** analysis runs a second
   time, **Then** the findings are the same components, identifiers, and
   severities as the first run.
3. **Given** a component with no package URL and no CPE, **When** analysis
   runs, **Then** that component stays in the inventory and produces no
   finding.
4. **Given** two catalog records that share an alias for the same
   vulnerability and affect the same component, **When** analysis runs,
   **Then** the project version shows one finding, not two.

---

### User Story 3 - Keep a triage decision (Priority: P3)

An operator reviews a finding, sets its state, and when required supplies a
justification. Publishing the same bill of materials again, or running
analysis again, leaves that decision and its history in place. A pipeline
credential cannot change triage.

**Why this priority**: Teams will not use a findings list that forgets which
items they have already judged.

**Independent Test**: Mark one finding not affected with a justification,
publish the same bill of materials again, and confirm the state, the
justification, and the history are still present. Attempt the same change
with a pipeline credential and confirm refusal.

**Acceptance Scenarios**:

1. **Given** an open finding, **When** an operator sets the state to not
   affected and chooses "code not present", **Then** the finding shows that
   state and justification, and the history gains one entry with the
   operator, the time, the previous state, and the new state.
2. **Given** a finding marked not affected, **When** the same bill of
   materials is published again and analysis runs, **Then** the finding still
   shows not affected, the same justification, and the same history.
3. **Given** a finding, **When** an operator sets the state to not affected
   without a justification, **Then** the change is refused and the finding
   and its history are unchanged.
4. **Given** a pipeline credential, **When** the pipeline tries to change a
   finding's state, **Then** the change is refused and the history is
   unchanged.
5. **Given** a finding on a component, **When** a later bill of materials for
   that project version no longer contains that component, **Then** that
   finding is no longer listed as an open finding.

---

### User Story 4 - Refresh findings from a new catalog (Priority: P4)

The operator replaces or extends the vulnerability catalog. Project versions
already on file gain findings for newly listed vulnerabilities, and lose
findings whose vulnerabilities were withdrawn, without anyone publishing the
bills of materials again. Triage on a finding that is still present is kept.

**Why this priority**: Dependency-Track is continuous. A portfolio that only
updates when a pipeline republishes will miss advisories released after the
build.

**Independent Test**: With a published inventory held constant, add one
catalog record that affects a stored component, run analysis, and confirm a
new finding appears. Remove that record, run analysis, and confirm the
finding is gone.

**Acceptance Scenarios**:

1. **Given** a stored component with no finding, **When** the operator loads
   a catalog record that affects it and analysis runs, **Then** a finding
   appears without a new bill of materials.
2. **Given** a triaged finding whose vulnerability remains in the catalog,
   **When** analysis runs after an unrelated catalog change, **Then** the
   triage state and history remain.
3. **Given** a finding whose vulnerability is removed from the catalog,
   **When** analysis runs, **Then** that finding is no longer listed.
4. **Given** a catalog document that contains a version constraint the system
   does not support, **When** the operator loads it, **Then** the load is
   refused with a reason and the previous catalog remains in effect.

---

### Edge Cases

- A bill of materials with an empty component list is accepted and clears
  that project version's inventory and open findings.
- Two components in one bill of materials with the same identity are stored
  once. Identity is the package URL when present, otherwise group, name, and
  version together.
- A bill of materials with more than 20,000 components is refused and does
  not change inventory.
- A component marked internal is stored and may match the local catalog. It
  is never transmitted to an external service. This feature has no external
  analysis service. A component is internal when the bill of materials carries
  the Dependency-Track internal-component mark.
- A component that omits its name or version makes the bill of materials
  invalid. The publish is refused and the stored inventory is unchanged.
- Creating a project version with an empty name, or a name and version that
  already exist, is refused.
- The first version of a project name is the current version. An operator can
  move the current marker. At most one version of a given name is current.
- A component whose package version falls outside every affected range on a
  catalog record produces no finding for that record.
- Two overlapping publishes of the same project version do not leave a mix of
  the two bills of materials. The inventory matches exactly one accepted
  document.
- A revoked credential is refused on the next call.
- An operator cannot revoke the last remaining operator credential.
- A pipeline credential cannot delete a project version or load a catalog.
- Deleting the current version of a name, while other versions of that name
  remain, makes the most recently created remaining version current.
- Severity on a catalog record with no recognized score is unrated.

## Requirements *(mandatory)*

### Functional Requirements

- **FR-001**: Operators MUST be able to create a project version identified by
  a name and a version, and MUST be refused when that pair already exists or
  when the name or version is empty.
- **FR-002**: Operators MUST be able to mark one version of a project name as
  current, and a list of projects MUST show which version is current. The
  first version of a name is current until an operator moves the marker.
- **FR-003**: Operators and pipelines MUST be able to publish a CycloneDX JSON
  bill of materials, specification 1.5 or 1.6, to an existing project version.
- **FR-004**: A document that is not a valid CycloneDX JSON bill of materials
  of those versions MUST be refused with a reason, and the stored inventory
  MUST remain unchanged.
- **FR-005**: An accepted bill of materials MUST replace the project version's
  component inventory. The stored components MUST be exactly the identities in
  that document, with duplicates collapsed.
- **FR-006**: Each stored component MUST keep its name and version and, when
  the document includes them, its group, package URL, CPE, and internal mark.
- **FR-007**: A bill of materials of more than 20,000 components MUST be
  refused without changing inventory.
- **FR-008**: Callers without a valid credential MUST be refused for every
  portfolio, catalog, and finding action, with no portfolio data in the
  response.
- **FR-009**: A pipeline credential MUST be able to publish bills of materials
  and read projects, components, and findings. It MUST NOT create or delete
  project versions, load a catalog, or change triage.
- **FR-010**: An operator credential MUST be able to create and delete project
  versions, publish, read, load a catalog, and change triage. Deleting a
  project version MUST remove its inventory and its findings.
- **FR-011**: A revoked credential MUST be refused.
- **FR-012**: Operators MUST be able to load a vulnerability catalog. A catalog
  document that uses an unsupported version constraint MUST be refused, and
  the previously loaded catalog MUST stay in effect.
- **FR-013**: The system MUST match each project version's components against
  the loaded catalog with no connection to an external service.
- **FR-014**: A component matches a catalog record when its package URL names
  the same package and its version is listed or falls in an affected range on
  that record, or when its CPE equals a CPE listed on that record.
- **FR-015**: Analysis MUST produce at most one finding per project version,
  component identity, and vulnerability. Catalog records that share an alias
  MUST count as one vulnerability.
- **FR-016**: Each finding MUST show the project version, component, vulnerability
  identifier, aliases known for that vulnerability, and a severity of
  critical, high, medium, low, or unrated.
- **FR-017**: Repeating analysis with an unchanged inventory and an unchanged
  catalog MUST yield the same findings, severities, and triage states.
- **FR-018**: When the catalog changes, analysis MUST add findings for newly
  affected stored components and MUST drop findings whose vulnerability is no
  longer in the catalog, without requiring a new bill of materials.
- **FR-019**: Operators MUST be able to set a finding's state to unset, in
  triage, exploitable, false positive, not affected, or resolved.
- **FR-020**: The state not affected MUST be refused unless the operator
  supplies one of these justifications: code not present, code not reachable,
  requires configuration, requires dependency, requires environment, protected
  by compiler, protected at runtime, protected at perimeter, or protected by
  a mitigating control.
- **FR-021**: The state false positive MUST be refused unless the operator
  supplies a non-empty note. Other states MAY include a note.
- **FR-022**: Every accepted triage change MUST append a history entry
  recording the actor, the time, the previous state, the new state, any
  justification, and any note. History MUST NOT be edited or deleted while
  the finding exists.
- **FR-023**: A triage decision MUST remain when analysis runs again or the
  same component and vulnerability are still present after a later publish.
- **FR-024**: A finding MUST no longer be listed when its component is absent
  from the latest accepted bill of materials or its vulnerability is absent
  from the catalog.
- **FR-025**: Components marked internal MUST be stored and MAY match the
  local catalog, and MUST NOT be sent to an external service.

### Key Entities

- **Project version**: A named release in the portfolio. Attributes: project
  name, version, whether it is the current version of that name, and the
  inventory from its latest accepted bill of materials.
- **Component**: One item in a project version's inventory. Attributes:
  identity (package URL, or group + name + version), display name, version,
  optional CPE, and whether it is internal.
- **Vulnerability**: One advisory in the catalog. Attributes: primary
  identifier, aliases, severity, and the packages, versions or ranges, and
  CPEs it affects.
- **Finding**: The statement that a component in a project version is affected
  by a vulnerability. Attributes: state, justification, note, and history.
- **Credential**: An operator or pipeline secret. Attributes: role, and
  whether it is revoked.
- **Triage history entry**: One append-only record of a state change on a
  finding.

## Success Criteria *(mandatory)*

### Measurable Outcomes

- **SC-001**: An operator can create a project version, publish a valid
  500-component bill of materials, and see all 500 components within 2
  minutes of starting.
- **SC-002**: For a portfolio of 50 project versions and 10,000 stored
  components, a newly loaded catalog record that affects one of those
  components is visible as a finding within 1 minute, without publishing a
  bill of materials again.
- **SC-003**: Two analysis runs on the same inventory and the same catalog
  produce the same set of findings, including component, vulnerability
  identifier, and severity, in 100% of repeated trials.
- **SC-004**: After an operator marks a finding not affected with a
  justification, publishing that bill of materials again leaves the state,
  justification, and history intact in 100% of trials where the component and
  vulnerability remain.
- **SC-005**: In a scripted check, a pipeline credential publishes a bill of
  materials and reads findings, and is refused when it tries to change triage,
  delete a project version, or load a catalog.
- **SC-006**: Every invalid bill of materials and unsupported catalog document
  described in the edge cases is refused with a reason, and a following read
  shows the previous inventory and catalog.

## Assumptions

- Readers of this spec know Dependency-Track as a portfolio of software
  components and the vulnerabilities in them. This feature replicates that
  core loop, not the whole product.
- Accepted bills of materials are CycloneDX JSON, specification 1.5 or 1.6.
  CycloneDX XML, and other bill-of-materials formats, are out of scope.
- Package URL comparison uses the package type, namespace, name, and version.
  Subpaths are ignored. Qualifiers other than those four parts are ignored
  for matching.
- Supported catalog version constraints are an explicit list of versions, and
  ranges that only use "introduced" and "fixed" bounds. Any other constraint
  is unsupported and fails the catalog load. An explicit version matches the
  component version as an exact string. A range is ordered by semantic
  version precedence (major, minor, patch). A range bound that is not a
  semantic version is an unsupported constraint.
- CPE matching is exact string equality. Wildcard CPEs are not expanded.
- Severity bands follow the usual critical / high / medium / low cut points
  when the catalog record carries a score. A record with no score is unrated.
  Score cut points are 9.0 critical, 7.0 high, 4.0 medium, and 0.1 low. A
  score of 0 is unrated. When a record has both a label and a score, the
  score decides the band.
- One organization uses the system. There are no separate tenants. Pipeline
  credentials can publish and read every project version.
- The vulnerability catalog is loaded by an operator from documents the
  organization already has, or by `POST /v1/sources/osv`, which copies
  advisories from the Open Source Vulnerabilities database into that catalog
  and then reconciles. Matching stays local: a later analysis does not call
  OSV. Scheduled NVD or GitHub Advisory downloads remain a later feature.
  The catalog's contents are the same facts
  those sources publish: identifiers, aliases, affected packages, and severity.
- This feature does not include a browser application, policy rules,
  notifications, exploit-prediction scores, license findings, hash or
  signature checks against package registries, VEX or VDR export, parent and
  child projects, collection projects, external commercial analyzers, or a
  wire-compatible Dependency-Track API.
- A later feature may add those capabilities. They are not required for this
  slice to be accepted.
- The first version of a project name is marked current automatically.
- Clocks used in triage history are the system's clock, recorded to the
  second.
- Two publishes of one project version are applied one after another. The
  stored inventory always equals the last document that was fully accepted.
