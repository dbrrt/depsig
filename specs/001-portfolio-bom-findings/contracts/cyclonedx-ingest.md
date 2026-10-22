# Contract: CycloneDX ingest

Accepted body for `PUT /v1/projects/{name}/versions/{version}/bom`.

A CycloneDX document is ingested directly. These manifests are converted to
CycloneDX 1.6 first: `package.json`, `package-lock.json`, `yarn.lock`,
`composer.json`, `composer.lock`, `Pipfile.lock`, SPDX JSON, `go.mod`,
`requirements.txt`, `Cargo.lock`, `Gemfile.lock`, and `pom.xml`.

A range such as `^1.2.3` is imported as `1.2.3`, the version named by the
range. A lockfile keeps the locked version. Entries with no concrete version
(`*`, `workspace:*`, `file:`, git URLs, Maven `${property}`) are omitted.
Composer platform packages (`php`, `ext-*`) are omitted. If the manifest is
recognized and every dependency is omitted, the request is `422`.

The converted document then follows the rules below.

The document MUST be JSON with:

| Field | Rule |
| --- | --- |
| `bomFormat` | String `CycloneDX`. |
| `specVersion` | String `1.5` or `1.6`. |
| `components` | Array, length 0 through 20,000. |

Each component:

| Field | Rule |
| --- | --- |
| `type` | Ignored for acceptance. Stored only via the other fields. |
| `name` | Required non-empty string. |
| `version` | Required non-empty string. |
| `group` | Optional string. |
| `purl` | Optional string. When present, MUST be a package URL with a type and a name. |
| `cpe` | Optional string. |
| `properties` | Optional array of `{ "name", "value" }`. |

Internal mark: a property whose `name` is
`dependencytrack:internal:is-internal-component`. The value is ignored.
Presence sets `internal` true.

Anything else in the document is ignored. The server does not resolve
`metadata.component`, dependencies, or external references in this feature.
Only `components[]` becomes inventory.

Rejection (`422`, code `invalid_bom`) happens before any write when:

- the body is not JSON, or the required fields are missing or the wrong type
- `specVersion` is not 1.5 or 1.6
- a component lacks `name` or `version`
- a present `purl` has no type or no name
- `components` length is greater than 20,000

An empty `components` array is valid and clears the inventory.

Identity and collapse rules are in [data-model.md](../data-model.md).
