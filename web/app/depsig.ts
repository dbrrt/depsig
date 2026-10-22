export const apiBase = process.env.DEPSIG_API ?? "http://127.0.0.1:9999";

export function apiHost() {
  return apiBase.replace(/^https?:\/\//, "");
}

export type ApiMetrics = {
  critical: number;
  high: number;
  medium: number;
  low: number;
  unrated: number;
  suppressed: number;
  open: number;
  risk: number;
};

export const emptyMetrics: ApiMetrics = {
  critical: 0,
  high: 0,
  medium: 0,
  low: 0,
  unrated: 0,
  suppressed: 0,
  open: 0,
  risk: 0,
};

export type ApiProject = {
  id: number;
  name: string;
  version: string;
  description: string | null;
  is_current: boolean;
  sbom: { components: number } | null;
  metrics?: ApiMetrics;
};

export type ApiComponent = {
  name: string;
  version: string;
  purl: string | null;
  cpe: string | null;
  group: string | null;
  internal: boolean;
};

export type ApiFinding = {
  id: number;
  component_identity: string;
  vulnerability_id: string;
  aliases?: string[];
  severity: string;
  state: string;
  justification: string | null;
  note: string | null;
};

export type ApiHistory = {
  at: number;
  actor_credential_id: number;
  from_state: string;
  to_state: string;
  justification: string | null;
  note: string | null;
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

export async function listComponents(name: string, version: string): Promise<ApiComponent[]> {
  const path = `/v1/projects/${encodeURIComponent(name)}/versions/${encodeURIComponent(version)}/components`;
  try {
    const response = await depsig(path);
    if (!response.ok) return [];
    const body = (await response.json()) as { components?: ApiComponent[] };
    return body.components ?? [];
  } catch {
    return [];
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
