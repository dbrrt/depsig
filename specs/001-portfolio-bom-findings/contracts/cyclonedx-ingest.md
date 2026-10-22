# Contract: CycloneDX ingest

Accepted body for `PUT /v1/projects/{name}/versions/{version}/bom`.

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
