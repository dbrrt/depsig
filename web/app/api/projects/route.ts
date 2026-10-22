const api = process.env.DEPSIG_API ?? "http://127.0.0.1:9999";

export async function POST(request: Request) {
  const body = await request.text();
  const response = await fetch(`${api}/v1/projects`, {
    method: "POST",
    headers: {
      Authorization: "Bearer test",
      "content-type": "application/json",
    },
    body,
    cache: "no-store",
  });
  return new Response(await response.text(), {
    status: response.status,
    headers: { "content-type": "application/json" },
  });
}
