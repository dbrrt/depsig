const api = process.env.DEPSIG_API ?? "http://127.0.0.1:9999";

type Params = { name: string; version: string };

function decodeSegment(value: string | string[]) {
  const raw = Array.isArray(value) ? (value[0] ?? "") : value;
  try {
    return decodeURIComponent(raw);
  } catch {
    return raw;
  }
}

export async function POST(_request: Request, context: { params: Params | Promise<Params> }) {
  const params = await context.params;
  const name = decodeSegment(params.name);
  const version = decodeSegment(params.version);
  const response = await fetch(`${api}/v1/projects/${encodeURIComponent(name)}/versions/${encodeURIComponent(version)}/current`, {
    method: "POST",
    headers: { Authorization: "Bearer test" },
    cache: "no-store",
  });
  return new Response(await response.text(), {
    status: response.status,
    headers: { "content-type": "application/json" },
  });
}
