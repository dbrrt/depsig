"use client";

import { useRouter } from "next/navigation";
import { useState, type ReactNode } from "react";
import { emptyMetrics, type ApiComponent, type ApiFinding, type ApiProject } from "./depsig";
import { FindingsAudit } from "./findings-audit";
import { projectPath } from "./paths";

export function ProjectOverview({
  project,
  findings,
  components,
  versions,
}: {
  project: ApiProject;
  findings: ApiFinding[];
  components: ApiComponent[];
  versions: ApiProject[];
}) {
  const router = useRouter();
  const [description, setDescription] = useState(project.description ?? "");
  const [error, setError] = useState<string | null>(null);
  const [pending, setPending] = useState<"save" | "current" | "bom" | "analyze" | null>(null);
  const described = Boolean(project.description && project.description.trim());
  const sbom = project.sbom;
  const findingCount = findings.length;
  const metrics = project.metrics ?? emptyMetrics;

  async function save() {
    setPending("save");
    setError(null);
    const trimmed = description.trim();
    const response = await fetch(apiPath(project.name, project.version), {
      method: "PATCH",
      headers: { "content-type": "application/json" },
      body: JSON.stringify({ description: trimmed.length === 0 ? null : trimmed }),
    });
    const body = (await response.json().catch(() => null)) as { error?: { message?: string } } | null;
    setPending(null);
    if (!response.ok) {
      setError(body?.error?.message ?? "Could not save the project.");
      return;
    }
    setDescription(trimmed);
    router.refresh();
  }

  async function markCurrent() {
    setPending("current");
    setError(null);
    const response = await fetch(`${apiPath(project.name, project.version)}/current`, { method: "POST" });
    const body = (await response.json().catch(() => null)) as { error?: { message?: string } } | null;
    setPending(null);
    if (!response.ok) {
      setError(body?.error?.message ?? "Could not mark this version current.");
      return;
    }
    router.refresh();
  }

  async function publishBom(file: File) {
    setPending("bom");
    setError(null);
    const response = await fetch(`${apiPath(project.name, project.version)}/bom`, {
      method: "PUT",
      headers: { "content-type": "application/json" },
      body: await file.text(),
    });
    const body = (await response.json().catch(() => null)) as { error?: { message?: string } } | null;
    setPending(null);
    if (!response.ok) {
      setError(body?.error?.message ?? "Could not publish the bill of materials.");
      return;
    }
    router.refresh();
  }

  async function analyze() {
    setPending("analyze");
    setError(null);
    const response = await fetch("/api/sources/osv", { method: "POST" });
    const body = (await response.json().catch(() => null)) as { vulnerabilities?: number; error?: { message?: string } } | null;
    setPending(null);
    if (!response.ok) {
      setError(body?.error?.message ?? "Could not check OSV.");
      return;
    }
    if ((body?.vulnerabilities ?? 0) === 0) {
      setError("OSV reported no advisories for these versions.");
    }
    router.refresh();
  }

  async function downloadBom() {
    const response = await fetch(`${apiPath(project.name, project.version)}/bom`);
    if (!response.ok) {
      setError("Could not export the bill of materials.");
      return;
    }
    const blob = await response.blob();
    const url = URL.createObjectURL(blob);
    const link = document.createElement("a");
    link.href = url;
    link.download = `${project.name}-${project.version}.cdx.json`;
    link.click();
    URL.revokeObjectURL(url);
  }

  return (
    <div className="flex min-h-0 flex-1 flex-col">
      <header className="px-5 pt-4">
        <p className="text-zinc-400">
          <a className="hover:text-zinc-700" href="/">
            /
          </a>
          <span className="px-1.5">›</span>
          <a className="hover:text-zinc-700" href="/">
            Portfolio
          </a>
          <span className="px-1.5">›</span>
          <span className="text-zinc-700">{project.name}</span>
        </p>
        <div className="mt-3 flex items-start justify-between gap-4">
          <div>
            <h1 className="flex flex-wrap items-center gap-2 text-lg font-semibold">
              <HomeIcon />
              Overview
              <span className={`rounded-full px-2 py-0.5 text-xs font-medium ${project.is_current ? "bg-emerald-50 text-emerald-700" : "bg-zinc-100 text-zinc-600"}`}>
                {project.is_current ? "Current" : "Stored"}
              </span>
              <span className="rounded-full bg-zinc-100 px-2 py-0.5 text-xs font-medium text-zinc-600">{project.version}</span>
            </h1>
            <p className="mt-1 text-zinc-500">Project version, bill of materials, and findings.</p>
            <div className="mt-2 flex flex-wrap gap-1">
              <MetricChip label="Critical" value={metrics.critical} tone="bg-rose-50 text-rose-700" />
              <MetricChip label="High" value={metrics.high} tone="bg-orange-50 text-orange-700" />
              <MetricChip label="Medium" value={metrics.medium} tone="bg-amber-50 text-amber-800" />
              <MetricChip label="Low" value={metrics.low} tone="bg-yellow-50 text-yellow-800" />
              <MetricChip label="Risk" value={metrics.risk} tone="bg-zinc-900 text-white" />
            </div>
          </div>
          <div className="flex items-center gap-2">
            <a className="rounded-md border border-zinc-200 px-3 py-1.5 font-medium hover:bg-zinc-50" href="/">
              Projects
            </a>
            <button className="rounded-md bg-blue-600 px-3 py-1.5 font-medium text-white hover:bg-blue-700 disabled:opacity-60" disabled={pending !== null} type="button" onClick={() => void save()}>
              {pending === "save" ? "Saving…" : "Save"}
            </button>
          </div>
        </div>
      </header>
      <div className="mt-4 border-t border-zinc-200" />
      {error ? <p className="mx-5 mt-4 rounded-md bg-rose-50 px-3 py-2 text-rose-800">{error}</p> : null}
      <div className="grid min-h-0 flex-1 content-start gap-4 overflow-auto p-5 xl:grid-cols-[minmax(0,1fr)_20rem]">
        <div className="min-w-0 space-y-4">
          <Panel title="Project">
            <Definition label="Name" value={project.name} />
            <div className="grid grid-cols-[10rem_1fr]">
              <div className="px-4 py-2.5 text-zinc-500">Version</div>
              <div className="px-4 py-2.5">
                {versions.length > 1 ? (
                  versions.map((item, index) => (
                    <span key={item.version}>
                      {index > 0 ? <span className="px-1 text-zinc-300">·</span> : null}
                      {item.version === project.version ? (
                        <span className="font-medium">{item.version}</span>
                      ) : (
                        <a className="text-zinc-500 hover:underline" href={projectPath(item.name, item.version)}>
                          {item.version}
                        </a>
                      )}
                    </span>
                  ))
                ) : (
                  project.version
                )}
              </div>
            </div>
            <Definition label="Status" value={project.is_current ? "Current" : "Stored"} />
            <div className="grid grid-cols-[10rem_1fr]">
              <label className="px-4 py-2.5 text-zinc-500" htmlFor="project-description">
                Description
              </label>
              <div className="px-4 py-2.5">
                <textarea
                  className="w-full rounded-md border border-zinc-300 px-2 py-1.5"
                  id="project-description"
                  rows={3}
                  value={description}
                  onChange={(event) => setDescription(event.target.value)}
                />
              </div>
            </div>
          </Panel>
          <Panel title="Bill of materials">
            <Definition label="SBOM" value={sbom == null ? "Not added" : sbom.components === 1 ? "1 component" : `${sbom.components} components`} />
            <Definition label="Components" value={sbom == null ? "—" : String(sbom.components)} />
            <Definition label="Findings" value={String(findingCount)} />
            <div className="grid grid-cols-[10rem_1fr]">
              <div className="px-4 py-2.5 text-zinc-500">Document</div>
              <div className="px-4 py-2.5">
                <input
                  accept=".json,application/json"
                  className="sr-only"
                  disabled={pending !== null}
                  id="project-sbom"
                  type="file"
                  onChange={(event) => {
                    const file = event.target.files?.[0];
                    event.target.value = "";
                    if (file) void publishBom(file);
                  }}
                />
                <label
                  className={`inline-block cursor-pointer rounded-md border border-zinc-200 px-3 py-1.5 hover:bg-zinc-50 ${pending !== null ? "pointer-events-none opacity-60" : ""}`}
                  htmlFor="project-sbom"
                >
                  {pending === "bom" ? "Publishing…" : sbom == null ? "Import package.json" : "Replace package.json"}
                </label>
                <p className="mt-1 text-zinc-500">
                  Choose a package.json. Dependencies become CycloneDX components. A range such as ^1.2.3 is imported as 1.2.3. package-lock.json, yarn.lock, and a CycloneDX file are accepted too.
                </p>
              </div>
            </div>
          </Panel>
          <Panel title="Components">
            {components.length === 0 ? (
              <p className="px-4 py-3 text-zinc-500">No components in this version.</p>
            ) : (
              <div className="max-h-64 overflow-auto">
                <table className="w-full text-left">
                  <thead className="bg-zinc-50 text-zinc-500">
                    <tr>
                      <th className="px-4 py-2 font-medium">Name</th>
                      <th className="px-4 py-2 font-medium">Version</th>
                      <th className="px-4 py-2 font-medium">Package URL</th>
                    </tr>
                  </thead>
                  <tbody>
                    {components.map((component) => (
                      <tr className="border-t border-zinc-100" key={`${component.name}@${component.version}@${component.purl ?? ""}`}>
                        <td className="px-4 py-2">{component.name}</td>
                        <td className="px-4 py-2">{component.version}</td>
                        <td className="px-4 py-2 text-zinc-500">{component.purl ? displayPurl(component.purl) : "—"}</td>
                      </tr>
                    ))}
                  </tbody>
                </table>
              </div>
            )}
          </Panel>
          <FindingsAudit findings={findings} />
        </div>
        <div className="space-y-4">
          <section className="rounded-lg border border-zinc-200">
            <h2 className="border-b border-zinc-200 px-4 py-2 font-medium">Actions</h2>
            <div className="grid grid-cols-1 gap-2 p-3">
              <button className="flex items-center justify-center gap-2 rounded-md border border-zinc-200 px-3 py-1.5 hover:bg-zinc-50 disabled:opacity-60" disabled={pending !== null} type="button" onClick={() => void analyze()}>
                <CheckIcon />
                {pending === "analyze" ? "Checking OSV…" : "Check OSV"}
              </button>
              <button className="flex items-center justify-center gap-2 rounded-md border border-zinc-200 px-3 py-1.5 hover:bg-zinc-50 disabled:opacity-60" disabled={pending !== null || sbom == null} type="button" onClick={() => void downloadBom()}>
                <DocumentIcon />
                Download SBOM
              </button>
              <label className={`flex cursor-pointer items-center justify-center gap-2 rounded-md border border-zinc-200 px-3 py-1.5 hover:bg-zinc-50 ${pending !== null ? "pointer-events-none opacity-60" : ""}`} htmlFor="project-sbom">
                <DocumentIcon />
                {pending === "bom" ? "Publishing…" : sbom == null ? "Import package.json" : "Replace package.json"}
              </label>
              <button className="flex items-center justify-center gap-2 rounded-md border border-zinc-200 px-3 py-1.5 hover:bg-zinc-50 disabled:opacity-60" disabled={pending !== null} type="button" onClick={() => void save()}>
                <PencilIcon />
                {pending === "save" ? "Saving…" : "Save description"}
              </button>
              {project.is_current ? (
                <p className="flex items-center justify-center gap-2 rounded-md border border-zinc-100 px-3 py-1.5 text-zinc-400">
                  <CheckIcon />
                  Current version
                </p>
              ) : (
                <button className="flex items-center justify-center gap-2 rounded-md border border-zinc-200 px-3 py-1.5 hover:bg-zinc-50 disabled:opacity-60" disabled={pending !== null} type="button" onClick={markCurrent}>
                  <CheckIcon />
                  {pending === "current" ? "Updating…" : "Mark current"}
                </button>
              )}
            </div>
          </section>
          <section className="rounded-lg border border-zinc-200">
            <div className="flex items-center justify-between border-b border-zinc-200 px-4 py-2">
              <h2 className="font-medium">Project health</h2>
              <a className="text-zinc-500 hover:text-zinc-800" href="/">
                Projects
              </a>
            </div>
            <ul className="px-4 py-2">
              <HealthItem
                ok={described}
                title={described ? "Description set" : "Description missing"}
                detail={described ? "This version explains what it is." : "Add a description so the portfolio explains this version."}
              />
              <HealthItem
                ok={sbom != null}
                title={sbom != null ? "Bill of materials added" : "Bill of materials missing"}
                detail={sbom != null ? `${sbom.components} component${sbom.components === 1 ? "" : "s"} inventoried.` : "Import a package.json for this version."}
              />
              <HealthItem
                ok={project.is_current}
                title={project.is_current ? "Current version" : "Stored version"}
                detail={project.is_current ? "This is the version shown in the portfolio." : "Mark it current to show it in the portfolio."}
              />
              <HealthItem
                ok={findingCount > 0}
                title={findingCount === 1 ? "1 finding" : `${findingCount} findings`}
                detail={sbom == null ? "OSV can be checked after a bill of materials is published." : findingCount === 0 ? "No findings yet. Check OSV to load advisories for these versions." : "Findings are recorded for this version."}
              />
            </ul>
          </section>
          <section className="rounded-lg border border-zinc-200">
            <div className="flex items-center justify-between border-b border-zinc-200 px-4 py-2">
              <h2 className="font-medium">Recent activity</h2>
              <span className="text-zinc-500">{findingCount === 1 ? "1 finding" : `${findingCount} findings`}</span>
            </div>
            {findings.length === 0 ? (
              <p className="px-4 py-3 text-zinc-500">No activity yet.</p>
            ) : (
              <ul>
                {findings.slice(0, 5).map((finding) => (
                  <li className="flex items-start justify-between gap-3 border-t border-zinc-100 px-4 py-2 first:border-t-0" key={finding.id}>
                    <div className="min-w-0">
                      <p className="truncate font-medium">{finding.vulnerability_id}</p>
                      <p className="truncate text-zinc-500">
                        {finding.component_identity} · {finding.severity}
                      </p>
                    </div>
                    <span className="shrink-0 text-zinc-400">{finding.state}</span>
                  </li>
                ))}
              </ul>
            )}
          </section>
        </div>
      </div>
    </div>
  );
}

function apiPath(name: string, version: string) {
  return `/api/projects/${encodeURIComponent(name)}/${encodeURIComponent(version)}`;
}

function displayPurl(purl: string) {
  try {
    return decodeURIComponent(purl);
  } catch {
    return purl;
  }
}

function MetricChip({ label, value, tone }: { label: string; value: number; tone: string }) {
  return (
    <span className={`rounded-full px-2 py-0.5 text-xs font-medium ${tone}`}>
      {label} {value}
    </span>
  );
}

function Panel({ title, children }: { title: string; children: ReactNode }) {
  return (
    <section className="overflow-hidden rounded-lg border border-zinc-200">
      <h2 className="border-b border-zinc-200 px-4 py-2 font-medium">{title}</h2>
      <div className="divide-y divide-zinc-100">{children}</div>
    </section>
  );
}

function Definition({ label, value }: { label: string; value: string }) {
  return (
    <div className="grid grid-cols-[10rem_1fr]">
      <div className="px-4 py-2.5 text-zinc-500">{label}</div>
      <div className="px-4 py-2.5">{value}</div>
    </div>
  );
}

function HealthItem({ ok, title, detail }: { ok: boolean; title: string; detail: string }) {
  return (
    <li className="flex gap-2 py-2">
      <span className={`mt-0.5 ${ok ? "text-emerald-600" : "text-amber-500"}`} aria-hidden="true">
        {ok ? <CheckIcon /> : <DotIcon />}
      </span>
      <div>
        <p className="font-medium">{title}</p>
        <p className="text-zinc-500">{detail}</p>
      </div>
    </li>
  );
}

function HomeIcon() {
  return (
    <svg aria-hidden="true" className="h-4 w-4" fill="none" stroke="currentColor" strokeWidth="1.8" viewBox="0 0 24 24">
      <path d="M4 11.5L12 4l8 7.5" />
      <path d="M7 10.5V20h10v-9.5" />
    </svg>
  );
}

function DocumentIcon() {
  return (
    <svg aria-hidden="true" className="h-4 w-4" fill="none" stroke="currentColor" strokeWidth="1.8" viewBox="0 0 24 24">
      <path d="M7 3.5h7l5 5V20a1 1 0 0 1-1 1H7a1 1 0 0 1-1-1V4.5a1 1 0 0 1 1-1z" />
      <path d="M14 3.5V9h5.5" />
    </svg>
  );
}

function PencilIcon() {
  return (
    <svg aria-hidden="true" className="h-4 w-4" fill="none" stroke="currentColor" strokeWidth="1.8" viewBox="0 0 24 24">
      <path d="M4 20h4l10-10-4-4L4 16v4z" />
      <path d="M12 6l4 4" />
    </svg>
  );
}

function CheckIcon() {
  return (
    <svg aria-hidden="true" className="h-4 w-4" fill="none" stroke="currentColor" strokeWidth="1.8" viewBox="0 0 24 24">
      <circle cx="12" cy="12" r="8" />
      <path d="M8.5 12.5l2.5 2.5 4.5-5" />
    </svg>
  );
}

function DotIcon() {
  return (
    <svg aria-hidden="true" className="h-4 w-4" fill="currentColor" viewBox="0 0 24 24">
      <circle cx="12" cy="12" r="4" />
    </svg>
  );
}
