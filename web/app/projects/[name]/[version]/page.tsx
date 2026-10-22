import { apiHost, listComponents, listFindings, listProjects } from "../../../depsig";
import { ProjectOverview } from "../../../project-overview";
import { AppShell } from "../../../shell";

export const dynamic = "force-dynamic";

type Params = { name: string; version: string };

function decodeSegment(value: string | string[]) {
  const raw = Array.isArray(value) ? (value[0] ?? "") : value;
  try {
    return decodeURIComponent(raw);
  } catch {
    return raw;
  }
}

export default async function ProjectPage({ params }: { params: Params | Promise<Params> }) {
  const resolved = await params;
  const name = decodeSegment(resolved.name);
  const version = decodeSegment(resolved.version);
  const { projects, error } = await listProjects();
  const project = projects.find((item) => item.name === name && item.version === version) ?? null;
  const findings = project ? await listFindings(name, version) : [];
  const components = project ? await listComponents(name, version) : [];
  const versions = projects.filter((item) => item.name === name);

  return (
    <AppShell api={apiHost()}>
      {error && !project ? <p className="mx-5 mt-4 rounded-md bg-amber-50 px-3 py-2 text-amber-800">{error}</p> : null}
      {project ? (
        <ProjectOverview key={`${project.name}@${project.version}`} project={project} findings={findings} components={components} versions={versions} />
      ) : (
        <div className="px-5 py-8">
          <h1 className="text-lg font-semibold">Project not found</h1>
          <p className="mt-1 text-zinc-500">{error ?? "This version is not in the portfolio."}</p>
          <a className="mt-4 inline-block rounded-md border border-zinc-200 px-3 py-1.5 hover:bg-zinc-50" href="/">
            Projects
          </a>
        </div>
      )}
    </AppShell>
  );
}
