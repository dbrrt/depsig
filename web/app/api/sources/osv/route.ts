const api = process.env.DEPSIG_API ?? "http://127.0.0.1:9999";

export async function POST() {
  const response = await fetch(`${api}/v1/sources/osv`, {
    method: "POST",
    headers: { Authorization: "Bearer test" },
    cache: "no-store",
  });
  return new Response(await response.text(), {
    status: response.status,
    headers: { "content-type": "application/json" },
  });
}
