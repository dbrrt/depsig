import { apiHost, emptyMetrics, listProjects, type ApiProject } from "./depsig";
import { ProjectsConsole, type ProjectRow } from "./projects-console";

export const dynamic = "force-dynamic";

async function loadRows(): Promise<{ projects: ProjectRow[]; error: string | null }> {
  const { projects, error } = await listProjects();
  return { projects: groupProjects(projects), error };
}

function groupProjects(versions: ApiProject[]): ProjectRow[] {
  const byName = new Map<string, ApiProject[]>();
  for (const version of versions) {
    const group = byName.get(version.name) ?? [];
    group.push(version);
    byName.set(version.name, group);
  }
  return [...byName.entries()]
    .sort(([a], [b]) => a.localeCompare(b))
    .map(([name, group]) => {
      const current = group.find((version) => version.is_current) ?? group[0];
      return {
        name,
        version: current.version,
        description: current.description,
        current: Boolean(current.is_current),
        versions: group.length,
        sbomComponents: current.sbom?.components ?? null,
        open: current.metrics?.open ?? emptyMetrics.open,
        risk: current.metrics?.risk ?? emptyMetrics.risk,
      };
    });
}

export default async function Home() {
  const { projects, error } = await loadRows();
  return <ProjectsConsole api={apiHost()} projects={projects} error={error} />;
}
