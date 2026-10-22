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

function target(name: string, version: string) {
  return `${api}/v1/projects/${encodeURIComponent(name)}/versions/${encodeURIComponent(version)}`;
}

export async function PATCH(request: Request, context: { params: Params | Promise<Params> }) {
  const params = await context.params;
  const response = await fetch(target(decodeSegment(params.name), decodeSegment(params.version)), {
    method: "PATCH",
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
