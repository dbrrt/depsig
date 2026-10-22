# Contract: HTTP API v1

JSON over HTTP/1.1. This is depsig's interface, not Dependency-Track's.

Authentication: `Authorization: Bearer <token>` on every route except none.
Missing or unknown or revoked token → `401` with no portfolio body.

Error body, all error statuses:

```json
{ "error": { "code": "invalid_bom", "message": "human-readable reason" } }
```

| Status | When |
| --- | --- |
| 401 | No valid credential. |
| 403 | Credential role cannot perform the action. |
| 404 | Project version or finding does not exist. |
| 409 | Project name and version already exist. |
| 422 | Bill of materials or catalog document or triage body is rejected. |
| 200 / 201 | Success, as listed below. |

Roles: `operator` may call every route. `pipeline` may call only the routes
marked pipeline-yes.

## Projects

### `POST /v1/projects` — operator

```json
{ "name": "payments", "version": "1.4.0", "description": "Checkout service" }
```

`description` is optional. `201` with the project version: `id`, `name`,
`version`, `is_current`, `description`, and `sbom`. `is_current` is true
when it is the first version of that name. `sbom` is `null` until a bill of
materials is accepted, then `{ "components": N }`. `409` on duplicate.
`422` when name or version is empty, or when description is not a string.

### `GET /v1/projects` — pipeline-yes

`200` with `{ "projects": [ { "id", "name", "version", "is_current", "description", "sbom", "metrics" } ] }`.

`metrics` counts findings that still affect the score. `false_positive` and
`not_affected` are `suppressed` and are left out of the severity counts.
`open` is the rest. `risk` is the Dependency-Track inherited score:
critical 10, high 5, medium 3, low 1, unrated 5, summed over open findings.

### `PATCH /v1/projects/{name}/versions/{version}` — operator

```json
{ "description": "Checkout service" }
```

`description` may be `null` or whitespace to clear it. `200` with the project
version. `404` if the version does not exist. `422` when description is
missing or not a string. Name, version, and the bill of materials are
unchanged.

### `POST /v1/projects/{name}/versions/{version}/current` — operator

`200` with the project version, `is_current: true`. The previous current
version of that name becomes not current. `404` if the version does not exist.

### `DELETE /v1/projects/{name}/versions/{version}` — operator

`200` with `{ "deleted": true }`. Removes inventory, findings, and history
for that version. `404` if it does not exist. If the deleted version was
current and other versions of the name remain, the most recently created
remaining version becomes current.

## Bills of materials and components

### `PUT /v1/projects/{name}/versions/{version}/bom` — pipeline-yes

Body is a CycloneDX JSON document, or a known manifest that depsig converts
to CycloneDX 1.6 before ingest. See [cyclonedx-ingest.md](cyclonedx-ingest.md).

`200` with `{ "components": <count> }`. Replaces inventory and reconciles
findings for that project version before responding. `404` if the project
version does not exist. `422` if the document is rejected; inventory
unchanged.

### `GET /v1/projects/{name}/versions/{version}/bom` — pipeline-yes

`200` with a CycloneDX 1.6 document built from the stored components.
`components` is empty when nothing has been published. `404` if the project
version does not exist.

### `GET /v1/projects/{name}/versions/{version}/components` — pipeline-yes

`200` with `{ "components": [ { "identity", "group", "name", "version", "purl", "cpe", "internal" } ] }`.

## Catalog and analysis

### `PUT /v1/catalog` — operator

Body is a catalog document. See [catalog-document.md](catalog-document.md).

`200` with `{ "vulnerabilities": <count> }`. Replaces the catalog and
reconciles every project version before responding. `422` leaves the previous
catalog and findings unchanged.

### `POST /v1/analysis` — pipeline-yes

No body. Reconciles every project version against the current catalog.
This does not call an external service.

### `POST /v1/sources/osv` — operator

No body. Asks [OSV](https://osv.dev) which inventoried package versions are
affected, stores those advisories as the local catalog, and reconciles
findings. Repeating `POST /v1/analysis` after that uses the stored catalog
and does not call OSV again.

Components with no package URL are skipped. Components marked internal are
not included in the query. A portfolio with nothing to query leaves the
catalog unchanged.

`200` with `{ "packages", "vulnerabilities", "findings" }`. `packages` is the
number of package versions sent. `vulnerabilities` is the catalog size after
alias merge. `findings` is the count across the portfolio.

`502` `osv_unavailable` when OSV cannot be reached or its document cannot be
read. The previous catalog and findings stay in place.

`403` when the credential is not an operator.
`200` with `{ "project_versions": <count>, "findings": <count> }`.

## Findings

### `GET /v1/projects/{name}/versions/{version}/findings` — pipeline-yes

`200` with:

```json
{
  "findings": [
    {
      "id": "...",
      "component_identity": "purl:pkg:npm/left-pad@1.0.0",
      "vulnerability_id": "CVE-2024-0001",
      "aliases": ["GHSA-xxxx-xxxx-xxxx"],
      "severity": "high",
      "state": "unset",
      "justification": null,
      "note": null
    }
  ]
}
```

Order is `(vulnerability_id, component_identity)` ascending, so repeat reads
are comparable.

### `POST /v1/findings/{id}/triage` — operator

```json
{
  "state": "not_affected",
  "justification": "code_not_present",
  "note": "optional"
}
```

`200` with the finding and `"history_entries": <count>`. `422` when the
state is unknown, `not_affected` lacks an allowed justification, or
`false_positive` lacks a non-empty note. A `422` does not append history.

`state` is one of `unset`, `in_triage`, `exploitable`, `false_positive`,
`not_affected`, `resolved`.

### `GET /v1/findings/{id}/history` — pipeline-yes

`200` with `{ "history": [ { "at", "actor_credential_id", "from_state", "to_state", "justification", "note" } ] }`
in append order.

## Credentials

### `POST /v1/credentials` — operator

```json
{ "role": "pipeline" }
```

`201` with `{ "id", "role", "token" }`. `token` is returned only in this
response.

### `DELETE /v1/credentials/{id}` — operator

`200` with `{ "revoked": true }`. The credential can no longer call the
interface. An operator cannot revoke the last non-revoked operator
credential (`409`).
