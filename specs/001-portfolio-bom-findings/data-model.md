# Data Model: Portfolio Bills of Materials and Findings

Logical model for feature `001-portfolio-bom-findings`. SQLite tables follow
these names and fields. Domain code uses the same names and does not import
SQLite.

## ProjectVersion

| Field | Rules |
| --- | --- |
| id | Stable identifier assigned at creation. |
| name | Required, non-empty. Case-sensitive. |
| version | Required, non-empty. Case-sensitive. |
| description | Optional. Empty or whitespace-only is stored as absent. |
| is_current | Boolean. Exactly one row per `name` is current. |
| has_sbom | Boolean. False until a bill of materials is accepted, including an empty component list. |
| created_at | System time, to the second. |

Unique `(name, version)`. The first version of a name is current. Setting
another version current clears the previous marker for that name in the same
write. Deleting a project version deletes its components, findings, and
triage history.

A project version is registered before it has a bill of materials. `has_sbom`
stays false and the component set stays empty until `PUT .../bom` accepts a
document. That publish replaces the component set and sets `has_sbom`.

## Component

Belongs to one ProjectVersion. Replaced as a set when a bill of materials is
accepted.

| Field | Rules |
| --- | --- |
| id | Stable for the life of this inventory row. |
| project_version_id | Required. |
| identity | See below. Unique per project version. |
| group | Optional. |
| name | Required. |
| version | Required. |
| purl | Optional. Package URL as published, before canonicalization. |
| cpe | Optional. Stored as given. |
| internal | Boolean. True when the Dependency-Track internal property is present. |

**Identity**

- With a package URL: `purl:` plus the canonical form `pkg:{type}/{namespace}/{name}@{version}`.
  Type is lowercased. Qualifiers and subpath are dropped. Namespace may be
  empty, in which case the slash that would precede the name is still a
  single slash (`pkg:npm/left-pad@1.0.0`).
- Without a package URL: `gnv:` plus group, name, and version separated by
  U+001F. Group may be empty.

Two bill-of-materials entries with the same identity collapse to one row.
The kept display fields are those of the first entry in the document.

## Vulnerability

Replaced as a set when a catalog document is accepted.

| Field | Rules |
| --- | --- |
| id | Display identifier after alias merge. Primary key. |
| aliases | Sorted remaining identifiers. |
| severity | `critical`, `high`, `medium`, `low`, or `unrated`. |
| affected_purls | Package URLs without version, plus exact versions and ranges. |
| cpes | Exact CPE strings. |

**Alias merge.** Build sets that connect any records whose ids or aliases
intersect. Display id is the smallest member that starts with `CVE-`, or the
smallest member if none do. Severity is taken from the record with a score
if any record in the set has one (score bands: ≥9.0 critical, ≥7.0 high,
≥4.0 medium, ≥0.1 low, otherwise unrated). If no record has a score, use the
label on the record whose id is the display id, or `unrated`.

**Range.** `introduced` is inclusive, `fixed` is exclusive. Missing
`introduced` means the range starts at the oldest version. Missing `fixed`
means the range has no upper bound. Both bounds, when present, must be
semantic versions. A version equal to `fixed` does not match. Pre-release
`1.0.0-rc.1` is less than `1.0.0`.

## Finding

| Field | Rules |
| --- | --- |
| id | Stable while this key lives. |
| project_version_id | Required. |
| component_identity | Identity string of the component. |
| vulnerability_id | Display id. |
| severity | Copied from the vulnerability at last reconcile. |
| aliases | Copied from the vulnerability at last reconcile. |
| state | See transitions. Default `unset`. |
| justification | Required when state is `not_affected`. Null otherwise. |
| note | Required and non-empty when state is `false_positive`. Optional otherwise. |

Unique `(project_version_id, component_identity, vulnerability_id)`.

**Reconcile** (pure function of one project version's components and the
catalog, applied inside the publish or catalog transaction):

1. Compute the desired set of keys and their severity and aliases.
2. Delete findings whose keys are not desired, and their history.
3. Update severity and aliases on desired keys that already exist. Do not
   change state, justification, note, or history.
4. Insert missing desired keys with state `unset` and empty history.

A desired key matches when the component's canonical package identity equals
an affected package and the component version is in that record's version
list or range, or the component CPE equals a listed CPE.

## TriageHistory

Append-only. No update or delete API. Rows disappear only when the parent
finding is deleted by reconcile or because the project version was deleted.

| Field | Rules |
| --- | --- |
| id | Monotonic per finding. |
| finding_id | Required. |
| actor_credential_id | The operator credential that made the change. |
| at | System time, to the second. |
| from_state | Previous state. |
| to_state | New state. |
| justification | Value after the change, if any. |
| note | Value after the change, if any. |

## Credential

| Field | Rules |
| --- | --- |
| id | Stable identifier. |
| role | `operator` or `pipeline`. |
| token_hash | SHA-256 of the bearer token. Unique. |
| revoked | Boolean, default false. |

The plaintext token is not stored. A revoked credential fails every call.

## State transitions

Finding state starts at `unset`. An operator may move from any state to any
state, including back to `unset`, subject to:

| Target state | Extra input |
| --- | --- |
| `not_affected` | Justification, one of: `code_not_present`, `code_not_reachable`, `requires_configuration`, `requires_dependency`, `requires_environment`, `protected_by_compiler`, `protected_at_runtime`, `protected_at_perimeter`, `protected_by_mitigating_control`. |
| `false_positive` | Non-empty note. |
| any other | Note optional. Justification cleared. |

A refused transition writes nothing and appends no history. An accepted
transition appends exactly one history row.

Pipeline credentials have no transition.

## Validation owned outside the tables

- CycloneDX JSON 1.5 or 1.6, component count ≤ 20,000, every component has
  name and version. Otherwise the project version row is untouched.
- Catalog constraints outside exact versions and introduced/fixed semantic
  ranges refuse the load. The previous vulnerability rows stay.
- Callers with no credential, or a revoked one, read and write nothing.
