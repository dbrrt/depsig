<!--
Sync Impact Report
- Version change: unversioned template → 1.0.0
- Modified principles:
  - [PRINCIPLE_1_NAME] → I. CycloneDX-Native Inventory
  - [PRINCIPLE_2_NAME] → II. Reproducible Project Analysis
  - [PRINCIPLE_3_NAME] → III. API-First Operation
  - [PRINCIPLE_4_NAME] → IV. Durable Finding Audit
  - [PRINCIPLE_5_NAME] → V. Test-First Behavior
- Added sections:
  - Technology and Compatibility Constraints
  - Spec-Driven Workflow
- Removed sections: none (template placeholders replaced)
- Follow-up TODOs: none
- Rationale: initial ratification for depsig, a Dependency-Track-class
  component analysis platform. Version 1.0.0 because no prior governance
  was in force.
-->

# depsig Constitution

## Core Principles

### I. CycloneDX-Native Inventory

The portfolio is a set of projects and versions whose components come from
CycloneDX bills of materials. A component's identity is its package URL when
one is present, and otherwise its group, name, and version. The system MUST
inventory every component class CycloneDX can describe, including libraries,
applications, containers, operating systems, firmware, hardware, and services.
Bills of materials that are not valid CycloneDX MUST be rejected without
changing stored inventory.

Rationale: Dependency-Track is a portfolio of bills of materials, not a
one-shot scanner. Identity rules are what make republishing and de-duplication
testable.

### II. Reproducible Project Analysis

Vulnerability analysis MUST run at project-version scope against a local
vulnerability catalog. Repeating analysis on an unchanged inventory and an
unchanged catalog MUST produce the same findings. A correct result MUST NOT
depend on a live call to an external advisory service. Components marked
internal MUST NOT be sent to any external service. When the catalog changes,
stored projects MUST be eligible for re-analysis without a new bill of
materials.

Rationale: Dependency-Track's internal analyzer is repeatable because it
matches mirrored data. Project scope preserves room for analyzers that need
the whole bill of materials.

### III. API-First Operation

Every capability an operator or a pipeline uses MUST be available through a
documented service interface. Publishing a bill of materials and reading
findings MUST be possible without a browser. A user interface, if added
later, MUST call that same interface rather than a private path.

Rationale: the product is operated from CI/CD. A screen that cannot be
scripted is not a replica of Dependency-Track.

### IV. Durable Finding Audit

Each finding MUST carry an analysis state. Suppressing a finding, or marking
it not affected, MUST require a justification from the allowed set. Triage
decisions MUST survive re-analysis and a later publish of the same project
version when the component and vulnerability are still present. Every triage
change MUST be appended to a history that records who changed it, when, and
the previous and new state. History MUST NOT be rewritten.

Rationale: without a durable audit trail the product is a scanner. Teams
need yesterday's decision to remain attached to today's finding.

### V. Test-First Behavior

Behavior covered by this constitution MUST be specified by failing tests
before the implementation that makes them pass. The required integration
coverage is the service contract and one path from a published bill of
materials to a triaged finding. A change that alters inventory identity,
matching, or audit history MUST extend those tests in the same change.

Rationale: the replica is defined by observable behavior. Tests are the
check that a Zig implementation still matches that behavior.

## Technology and Compatibility Constraints

depsig is a Dependency-Track-class platform implemented in Zig. The server
MUST build as one deployable Zig artifact. Persistence, the service
interface, and catalog import MUST sit behind explicit boundaries so the
core matching and audit rules do not depend on a particular database or HTTP
library.

The first releases aim at the same concepts as Dependency-Track: projects,
versions, components, bills of materials, findings, and triage. They MUST
NOT claim wire-level compatibility with Dependency-Track v4 or v5. A
divergence from Dependency-Track behavior MUST be written in the feature
spec before it is implemented.

Secrets, including tokens and keys for any later external analyzer, MUST
come from configuration outside the repository. The repository MUST NOT
contain credentials.

## Spec-Driven Workflow

Spec Kit is the source of truth for what depsig does. Product changes follow
constitution, specification, plan, tasks, then implementation. A change to
portfolio, analysis, or audit behavior MUST update the feature specification
before code. Public interface changes MUST name whether existing pipeline
clients keep working.

Reviews MUST check new work against these principles. Complexity beyond a
single deployable service, or a new external analyzer, MUST be justified in
the implementation plan.

## Governance

This constitution supersedes informal practice and ad-hoc prompts. Amendments
MUST be made in this file, with a version bump and an updated last-amended
date. Versioning is semantic: MAJOR for a principle removed or redefined in
a way that invalidates prior specs, MINOR for a new principle or a material
expansion, PATCH for wording that does not change obligations. An amendment
that invalidates an accepted spec MUST name the migration in the amendment
comment.

Compliance is reviewed when a specification, plan, or pull request changes
inventory, analysis, audit, or the public interface. The reviewer checks the
change against the principles above. Guidance for day-to-day commands lives
in the Spec Kit skills under `.cursor/skills/`.

**Version**: 1.0.0 | **Ratified**: 2026-10-21 | **Last Amended**: 2026-10-21
