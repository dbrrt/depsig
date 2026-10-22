"use client";

import { useRouter } from "next/navigation";
import { useState, type FormEvent } from "react";

export function NewProjectModal({ open, onClose }: { open: boolean; onClose: () => void }) {
  const router = useRouter();
  const [name, setName] = useState("");
  const [version, setVersion] = useState("");
  const [description, setDescription] = useState("");
  const [error, setError] = useState<string | null>(null);
  const [pending, setPending] = useState(false);

  if (!open) return null;

  async function submit(event: FormEvent<HTMLFormElement>) {
    event.preventDefault();
    setPending(true);
    setError(null);
    const response = await fetch("/api/projects", {
      method: "POST",
      headers: { "content-type": "application/json" },
      body: JSON.stringify({
        name: name.trim(),
        version: version.trim(),
        description: description.trim(),
      }),
    });
    const body = (await response.json().catch(() => null)) as { error?: { message?: string } } | null;
    setPending(false);
    if (!response.ok) {
      setError(body?.error?.message ?? "Could not register the project.");
      return;
    }
    setName("");
    setVersion("");
    setDescription("");
    onClose();
    router.refresh();
  }

  return (
    <div className="fixed inset-0 z-20 flex items-center justify-center bg-zinc-900/40 p-4" onMouseDown={onClose}>
      <div
        aria-labelledby="new-project-title"
        aria-modal="true"
        className="w-full max-w-md rounded-xl border border-zinc-200 bg-white p-5 shadow-lg"
        role="dialog"
        onMouseDown={(event) => event.stopPropagation()}
        onKeyDown={(event) => {
          if (event.key === "Escape") onClose();
        }}
      >
        <h2 className="text-base font-semibold" id="new-project-title">
          Register a project
        </h2>
        <p className="mt-1 text-zinc-500">The bill of materials can be added after the project is registered.</p>
        <form className="mt-4 flex flex-col gap-3" onSubmit={submit}>
          <label className="font-medium" htmlFor="project-name">
            Name
            <input
              className="mt-1 w-full rounded-md border border-zinc-300 px-2 py-1.5 font-normal"
              id="project-name"
              required
              value={name}
              onChange={(event) => setName(event.target.value)}
            />
          </label>
          <label className="font-medium" htmlFor="project-version">
            Version
            <input
              className="mt-1 w-full rounded-md border border-zinc-300 px-2 py-1.5 font-normal"
              id="project-version"
              required
              value={version}
              onChange={(event) => setVersion(event.target.value)}
            />
          </label>
          <label className="font-medium" htmlFor="project-description">
            Description
            <textarea
              className="mt-1 w-full rounded-md border border-zinc-300 px-2 py-1.5 font-normal"
              id="project-description"
              rows={3}
              value={description}
              onChange={(event) => setDescription(event.target.value)}
            />
          </label>
          {error ? <p className="text-rose-700">{error}</p> : null}
          <div className="mt-1 flex justify-end gap-2">
            <button className="rounded-md px-3 py-1.5 text-zinc-600 hover:bg-zinc-100" type="button" onClick={onClose}>
              Cancel
            </button>
            <button className="rounded-md bg-blue-600 px-3 py-1.5 font-medium text-white hover:bg-blue-700 disabled:opacity-60" disabled={pending} type="submit">
              {pending ? "Registering…" : "Register"}
            </button>
          </div>
        </form>
      </div>
    </div>
  );
}
