const api = process.env.DEPSIG_API ?? "http://127.0.0.1:9999";

type Params = { id: string };

export async function GET(_request: Request, context: { params: Params | Promise<Params> }) {
  const params = await context.params;
  const response = await fetch(`${api}/v1/findings/${encodeURIComponent(params.id)}/history`, {
    headers: { Authorization: "Bearer test" },
    cache: "no-store",
  });
  return new Response(await response.text(), {
    status: response.status,
    headers: { "content-type": "application/json" },
  });
}
