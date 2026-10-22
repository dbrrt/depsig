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

export async function GET(_request: Request, context: { params: Params | Promise<Params> }) {
  const params = await context.params;
  const name = decodeSegment(params.name);
  const version = decodeSegment(params.version);
  const response = await fetch(`${api}/v1/projects/${encodeURIComponent(name)}/versions/${encodeURIComponent(version)}/bom`, {
    headers: { Authorization: "Bearer test" },
    cache: "no-store",
  });
  return new Response(await response.text(), {
    status: response.status,
    headers: { "content-type": "application/json" },
  });
}

export async function PUT(request: Request, context: { params: Params | Promise<Params> }) {
  const params = await context.params;
  const name = decodeSegment(params.name);
  const version = decodeSegment(params.version);
  const response = await fetch(`${api}/v1/projects/${encodeURIComponent(name)}/versions/${encodeURIComponent(version)}/bom`, {
    method: "PUT",
    headers: {
      Authorization: "Bearer test",
      "content-type": "application/json",
    },
    body: await request.text(),
    cache: "no-store",
  });
  return new Response(await response.text(), {
    status: response.status,
    headers: { "content-type": "application/json" },
  });
}
