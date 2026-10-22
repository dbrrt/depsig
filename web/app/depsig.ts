export const apiBase = process.env.DEPSIG_API ?? "http://127.0.0.1:9999";

export function apiHost() {
  return apiBase.replace(/^https?:\/\//, "");
}

export type ApiProject = {
  id: number;
  name: string;
  version: string;
  description: string | null;
  is_current: boolean;
  sbom: { components: number } | null;
};

export type ApiFinding = {
  id: number;
  component_identity: string;
  vulnerability_id: string;
  severity: string;
  state: string;
};

async function depsig(path: string) {
  return fetch(`${apiBase}${path}`, {
    headers: { Authorization: "Bearer test" },
    cache: "no-store",
  });
}

export async function listProjects(): Promise<{ projects: ApiProject[]; error: string | null }> {
  try {
    const response = await depsig("/v1/projects");
    if (!response.ok) return { projects: [], error: `The API returned ${response.status}.` };
    const body = (await response.json()) as { projects?: ApiProject[] };
    return { projects: body.projects ?? [], error: null };
  } catch {
    return { projects: [], error: `Cannot reach the API at ${apiBase}.` };
  }
}

export async function listFindings(name: string, version: string): Promise<ApiFinding[]> {
  const path = `/v1/projects/${encodeURIComponent(name)}/versions/${encodeURIComponent(version)}/findings`;
  try {
    const response = await depsig(path);
    if (!response.ok) return [];
    const body = (await response.json()) as { findings?: ApiFinding[] };
    return body.findings ?? [];
  } catch {
    return [];
  }
}
