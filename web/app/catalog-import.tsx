"use client";

import { useState } from "react";

export function CatalogImport() {
  const [error, setError] = useState<string | null>(null);
  const [result, setResult] = useState<string | null>(null);
  const [pending, setPending] = useState(false);

  async function publish(file: File) {
    setPending(true);
    setError(null);
    setResult(null);
    const response = await fetch("/api/catalog", {
      method: "PUT",
      headers: { "content-type": "application/json" },
      body: await file.text(),
    });
    const body = (await response.json().catch(() => null)) as { vulnerabilities?: number; error?: { message?: string } } | null;
    setPending(false);
    if (!response.ok) {
      setError(body?.error?.message ?? "Could not load the catalog.");
      return;
    }
    const count = body?.vulnerabilities ?? 0;
    setResult(count === 1 ? "Loaded 1 vulnerability and reconciled every project." : `Loaded ${count} vulnerabilities and reconciled every project.`);
  }

  return (
    <div className="flex min-h-0 flex-1 flex-col">
      <header className="px-5 pt-4">
        <p className="text-zinc-400">
          <a className="hover:text-zinc-700" href="/">
            /
          </a>
          <span className="px-1.5">›</span>
          <span className="text-zinc-700">Catalog</span>
        </p>
        <h1 className="mt-3 text-lg font-semibold">Vulnerability catalog</h1>
        <p className="mt-1 text-zinc-500">Replace the local catalog. Findings are reconciled as soon as the document is accepted.</p>
      </header>
      <div className="mt-4 border-t border-zinc-200" />
      <div className="max-w-xl space-y-3 p-5">
        <input
          accept="application/json,.json"
          className="sr-only"
          id="catalog-file"
          type="file"
          onChange={(event) => {
            const file = event.target.files?.[0];
            event.target.value = "";
            if (file) void publish(file);
          }}
        />
        <label className="inline-block cursor-pointer rounded-md bg-blue-600 px-3 py-1.5 font-medium text-white hover:bg-blue-700" htmlFor="catalog-file">
          {pending ? "Loading…" : "Import catalog JSON"}
        </label>
        <p className="text-zinc-500">
          The file is a JSON object with a vulnerabilities array. Each record needs an id. Affected packages use a purl without a version, plus exact versions or semantic ranges. A score from 0 to 10 sets the severity.
        </p>
        {error ? <p className="rounded-md bg-rose-50 px-3 py-2 text-rose-800">{error}</p> : null}
        {result ? <p className="rounded-md bg-emerald-50 px-3 py-2 text-emerald-800">{result}</p> : null}
      </div>
    </div>
  );
}
