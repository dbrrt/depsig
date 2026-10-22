const api = process.env.DEPSIG_API ?? "http://127.0.0.1:9999";

export async function PUT(request: Request) {
  const response = await fetch(`${api}/v1/catalog`, {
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
