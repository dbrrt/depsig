"use client";

import { useRouter } from "next/navigation";
import { useState, type ReactNode } from "react";
import { NewProjectModal } from "./new-project-modal";
import { projectPath } from "./paths";
import { AppShell } from "./shell";

export type ProjectRow = {
  name: string;
  version: string;
  description: string | null;
  current: boolean;
  versions: number;
  sbomComponents: number | null;
  open: number;
  risk: number;
};

type Filter = "all" | "current";

export function ProjectsConsole({
  api,
  projects,
  error,
}: {
  api: string;
  projects: ProjectRow[];
  error: string | null;
}) {
  const [filter, setFilter] = useState<Filter>("all");
  const [collapsed, setCollapsed] = useState(false);
  const [grid, setGrid] = useState(false);
  const [creating, setCreating] = useState(false);
  const visible = filter === "current" ? projects.filter((project) => project.current) : projects;
  const currentCount = projects.filter((project) => project.current).length;

  return (
    <AppShell api={api}>
          <header className="px-5 pt-4">
            <p className="text-zinc-400">
              <span>/</span>
              <span className="px-1.5">›</span>
              <span className="text-zinc-700">Portfolio</span>
            </p>
            <div className="mt-3 flex items-start justify-between gap-4">
              <div>
                <h1 className="flex items-center gap-2 text-lg font-semibold">
                  <LayersIcon />
                  Projects
                </h1>
                <p className="mt-1 text-zinc-500">Browse project versions and their bills of materials.</p>
              </div>
              <div className="flex items-center gap-2">
                <button className="rounded-md bg-blue-600 px-3 py-1.5 font-medium text-white hover:bg-blue-700" type="button" onClick={() => setCreating(true)}>
                  New Project
                </button>
                <div className="flex rounded-md border border-zinc-200 p-0.5">
                  <IconButton label="List" pressed={!grid} onClick={() => setGrid(false)}>
                    <ListIcon />
                  </IconButton>
                  <IconButton label="Grid" pressed={grid} onClick={() => setGrid(true)}>
                    <GridIcon />
                  </IconButton>
                </div>
              </div>
            </div>
          </header>
          <div className="mt-4 border-t border-zinc-200" />
          {error ? <p className="mx-5 mt-4 rounded-md bg-amber-50 px-3 py-2 text-amber-800">{error}</p> : null}
          <div className="flex min-h-0 flex-1 gap-4 p-5">
            {collapsed ? (
              <button
                className="h-8 rounded-md bg-zinc-900 px-2 text-white"
                type="button"
                onClick={() => setCollapsed(false)}
              >
                Filters
              </button>
            ) : (
              <div className="w-48 shrink-0">
                <button
                  className="mb-3 flex w-full items-center justify-center gap-2 rounded-md bg-zinc-900 px-3 py-1.5 font-medium text-white"
                  type="button"
                  onClick={() => setCollapsed(true)}
                >
                  <CollapseIcon />
                  Collapse
                </button>
                <FilterRow label="All" count={projects.length} icon={<AllIcon />} selected={filter === "all"} onClick={() => setFilter("all")} />
                <FilterRow
                  label="Current"
                  count={currentCount}
                  icon={<CheckIcon />}
                  selected={filter === "current"}
                  onClick={() => setFilter("current")}
                />
              </div>
            )}
            {grid ? <ProjectGrid projects={visible} /> : <ProjectTable projects={visible} />}
          </div>
      <NewProjectModal open={creating} onClose={() => setCreating(false)} />
    </AppShell>
  );
}

function ProjectTable({ projects }: { projects: ProjectRow[] }) {
  const router = useRouter();
  return (
    <div className="min-w-0 flex-1 overflow-auto rounded-lg border border-zinc-200">
      <table className="w-full border-collapse text-left">
        <thead className="bg-zinc-50 text-zinc-500">
          <tr>
            <th className="px-4 py-2.5 font-medium">Name</th>
            <th className="px-4 py-2.5 font-medium">Status</th>
            <th className="px-4 py-2.5 font-medium">Description</th>
            <th className="px-4 py-2.5 font-medium">Versions</th>
            <th className="px-4 py-2.5 font-medium">SBOM</th>
            <th className="px-4 py-2.5 font-medium">Findings</th>
            <th className="px-4 py-2.5 font-medium">Risk</th>
            <th className="w-10 px-3 py-2.5" />
          </tr>
        </thead>
        <tbody>
          {projects.length === 0 ? (
            <tr>
              <td className="px-4 py-8 text-zinc-500" colSpan={8}>
                No project versions yet.
              </td>
            </tr>
          ) : (
            projects.map((project) => {
              const href = projectPath(project.name, project.version);
              return (
                <tr
                  className="cursor-pointer border-t border-zinc-100 hover:bg-zinc-50"
                  key={project.name}
                  onClick={(event) => {
                    const target = event.target as HTMLElement;
                    if (target.closest("a")) return;
                    router.push(href);
                  }}
                >
                  <td className="px-4 py-3">
                    <div className="flex items-center gap-3">
                      <span className="flex h-8 w-8 items-center justify-center rounded-md bg-blue-50 text-blue-700">
                        <LayersIcon />
                      </span>
                      <span>
                        <a className="block font-medium hover:underline" href={href}>
                          {project.name}
                        </a>
                        <span className="block text-zinc-500">{project.version}</span>
                      </span>
                    </div>
                  </td>
                  <td className="px-4 py-3">
                    <StatusPill current={project.current} />
                  </td>
                  <td className="px-4 py-3 text-zinc-500">{project.description ?? "No description"}</td>
                  <td className="px-4 py-3">{project.versions}</td>
                <td className="px-4 py-3 text-zinc-500">{sbomLabel(project.sbomComponents)}</td>
                <td className="px-4 py-3">{project.open}</td>
                <td className="px-4 py-3 font-medium">{project.risk}</td>
                <td className="px-3 py-3 text-zinc-400">
                    <a aria-label={`Edit ${project.name}`} className="hover:text-zinc-700" href={href}>
                      <GearIcon />
                    </a>
                  </td>
                </tr>
              );
            })
          )}
        </tbody>
      </table>
    </div>
  );
}

function ProjectGrid({ projects }: { projects: ProjectRow[] }) {
  if (projects.length === 0) {
    return <p className="flex-1 px-2 py-8 text-zinc-500">No project versions yet.</p>;
  }
  return (
    <div className="grid flex-1 content-start gap-3 sm:grid-cols-2 xl:grid-cols-3">
      {projects.map((project) => (
        <a className="rounded-lg border border-zinc-200 p-4 hover:border-zinc-300 hover:bg-zinc-50" href={projectPath(project.name, project.version)} key={project.name}>
          <div className="flex items-center gap-3">
            <span className="flex h-8 w-8 items-center justify-center rounded-md bg-blue-50 text-blue-700">
              <LayersIcon />
            </span>
            <div>
              <h2 className="font-medium">{project.name}</h2>
              <p className="text-zinc-500">{project.version}</p>
            </div>
          </div>
          <p className="mt-3 text-zinc-500">{project.description ?? "No description"}</p>
          <div className="mt-3 flex items-center gap-2">
            <StatusPill current={project.current} />
            <span className="text-zinc-500">{sbomLabel(project.sbomComponents)}</span>
            <span className="text-zinc-500">{project.open} open</span>
            <span className="font-medium">risk {project.risk}</span>
          </div>
        </a>
      ))}
    </div>
  );
}

function sbomLabel(components: number | null) {
  if (components == null) return "Not added";
  return components === 1 ? "1 component" : `${components} components`;
}

function StatusPill({ current }: { current: boolean }) {
  const className = current ? "bg-emerald-50 text-emerald-700" : "bg-zinc-100 text-zinc-600";
  return <span className={`rounded-full px-2 py-0.5 text-xs font-medium ${className}`}>{current ? "Current" : "Stored"}</span>;
}

function FilterRow({
  label,
  count,
  icon,
  selected,
  onClick,
}: {
  label: string;
  count: number;
  icon: ReactNode;
  selected: boolean;
  onClick: () => void;
}) {
  return (
    <button
      className={`flex w-full items-center gap-2 rounded-md px-2 py-1.5 text-left ${selected ? "bg-zinc-100 font-medium" : "hover:bg-zinc-50"}`}
      type="button"
      onClick={onClick}
    >
      <span className="text-zinc-500">{icon}</span>
      <span className="flex-1">{label}</span>
      <span className="text-zinc-400">{count}</span>
    </button>
  );
}

function IconButton({
  label,
  pressed,
  onClick,
  children,
}: {
  label: string;
  pressed?: boolean;
  onClick?: () => void;
  children: ReactNode;
}) {
  return (
    <button
      aria-label={label}
      aria-pressed={pressed}
      className={`rounded p-1.5 text-zinc-500 hover:bg-zinc-100 ${pressed ? "bg-zinc-100 text-zinc-900" : ""}`}
      type="button"
      onClick={onClick}
    >
      {children}
    </button>
  );
}

function LayersIcon() {
  return (
    <svg aria-hidden="true" className="h-4 w-4" fill="none" stroke="currentColor" strokeWidth="1.8" viewBox="0 0 24 24">
      <path d="M12 3l9 5-9 5-9-5 9-5z" />
      <path d="M3 12l9 5 9-5" />
      <path d="M3 17l9 5 9-5" />
    </svg>
  );
}

function ListIcon() {
  return (
    <svg aria-hidden="true" className="h-4 w-4" fill="none" stroke="currentColor" strokeWidth="1.8" viewBox="0 0 24 24">
      <path d="M8 6h12M8 12h12M8 18h12" />
      <path d="M4 6h.01M4 12h.01M4 18h.01" />
    </svg>
  );
}

function GridIcon() {
  return (
    <svg aria-hidden="true" className="h-4 w-4" fill="none" stroke="currentColor" strokeWidth="1.8" viewBox="0 0 24 24">
      <rect x="4" y="4" width="6" height="6" rx="1" />
      <rect x="14" y="4" width="6" height="6" rx="1" />
      <rect x="4" y="14" width="6" height="6" rx="1" />
      <rect x="14" y="14" width="6" height="6" rx="1" />
    </svg>
  );
}

function CollapseIcon() {
  return (
    <svg aria-hidden="true" className="h-3.5 w-3.5" fill="none" stroke="currentColor" strokeWidth="1.8" viewBox="0 0 24 24">
      <rect x="4" y="5" width="16" height="14" rx="2" />
      <path d="M10 5v14" />
    </svg>
  );
}

function AllIcon() {
  return (
    <svg aria-hidden="true" className="h-4 w-4" fill="none" stroke="currentColor" strokeWidth="1.8" viewBox="0 0 24 24">
      <rect x="4" y="4" width="6" height="6" />
      <rect x="14" y="4" width="6" height="6" />
      <rect x="4" y="14" width="6" height="6" />
      <rect x="14" y="14" width="6" height="6" />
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

function GearIcon() {
  return (
    <svg aria-hidden="true" className="h-4 w-4" fill="none" stroke="currentColor" strokeWidth="1.8" viewBox="0 0 24 24">
      <circle cx="12" cy="12" r="3" />
      <path d="M12 3.5v2.2M12 18.3v2.2M3.5 12h2.2M18.3 12h2.2M6 6l1.6 1.6M16.4 16.4L18 18M18 6l-1.6 1.6M7.6 16.4L6 18" />
    </svg>
  );
}
