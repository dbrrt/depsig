const api = process.env.DEPSIG_API ?? "http://127.0.0.1:9999";

type Params = { id: string };

export async function POST(request: Request, context: { params: Params | Promise<Params> }) {
  const params = await context.params;
  const response = await fetch(`${api}/v1/findings/${encodeURIComponent(params.id)}/triage`, {
    method: "POST",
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
