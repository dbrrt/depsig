# Contract: Catalog document

Accepted body for `PUT /v1/catalog`. One document replaces the whole catalog.

```json
{
  "vulnerabilities": [
    {
      "id": "GHSA-xxxx-xxxx-xxxx",
      "aliases": ["CVE-2024-0001"],
      "severity": "high",
      "score": 7.5,
      "affected": [
        {
          "purl": "pkg:npm/left-pad",
          "versions": ["1.0.0"],
          "ranges": [{ "introduced": "0.1.0", "fixed": "1.2.0" }]
        }
      ],
      "cpes": ["cpe:2.3:a:example:left-pad:1.0.0:*:*:*:*:*:*:*"]
    }
  ]
}
```

| Field | Rule |
| --- | --- |
| `vulnerabilities` | Required array. Empty is valid and clears the catalog and all findings. |
| `id` | Required non-empty string. |
| `aliases` | Optional array of non-empty strings. |
| `severity` | Optional. One of `critical`, `high`, `medium`, `low`, `unrated`. |
| `score` | Optional number from 0 to 10 inclusive. When present, it overrides `severity`. Bands: ≥9.0 critical, ≥7.0 high, ≥4.0 medium, ≥0.1 low, else unrated. |
| `affected` | Optional array. |
| `affected[].purl` | Package URL of the package **without** a version. Type and name required. |
| `affected[].versions` | Optional array of exact version strings. |
| `affected[].ranges` | Optional array. Each object may contain `introduced`, `fixed`, or both. No other keys. Bounds MUST be semantic versions (`MAJOR.MINOR.PATCH` with an optional `-prerelease`). `introduced` inclusive, `fixed` exclusive. |
| `cpes` | Optional array of strings compared exactly to a component CPE. |

An affected entry MUST have a `purl` and at least one of `versions` or
`ranges`. A vulnerability with neither `affected` nor `cpes` is stored and
matches nothing.

Rejection (`422`, code `invalid_catalog`) happens before any write when any
record breaks the rules above, including a range bound that is not a semantic
version, a range key other than `introduced` or `fixed`, a package URL that
includes a version, or a score outside 0–10.

Alias merge and display ids are in [data-model.md](../data-model.md). Two
records that share an id or alias become one vulnerability before matching.
