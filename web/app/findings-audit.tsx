"use client";

import { useRouter } from "next/navigation";
import { useMemo, useState, type FormEvent } from "react";
import type { ApiFinding, ApiHistory } from "./depsig";

const states = ["unset", "in_triage", "exploitable", "false_positive", "not_affected", "resolved"] as const;
const severities = ["critical", "high", "medium", "low", "unrated"] as const;
const justifications = [
  "code_not_present",
  "code_not_reachable",
  "requires_configuration",
  "requires_dependency",
  "requires_environment",
  "protected_by_compiler",
  "protected_at_runtime",
  "protected_at_perimeter",
  "protected_by_mitigating_control",
] as const;

export function FindingsAudit({ findings }: { findings: ApiFinding[] }) {
  const router = useRouter();
  const [severity, setSeverity] = useState("all");
  const [state, setState] = useState("all");
  const [hideSuppressed, setHideSuppressed] = useState(true);
  const [selected, setSelected] = useState<number | null>(findings[0]?.id ?? null);
  const [history, setHistory] = useState<ApiHistory[] | null>(null);
  const [error, setError] = useState<string | null>(null);
  const [pending, setPending] = useState(false);

  const visible = useMemo(
    () =>
      findings.filter((finding) => {
        if (severity !== "all" && finding.severity !== severity) return false;
        if (state !== "all" && finding.state !== state) return false;
        if (hideSuppressed && (finding.state === "false_positive" || finding.state === "not_affected")) return false;
        return true;
      }),
    [findings, severity, state, hideSuppressed],
  );
  const current = visible.find((finding) => finding.id === selected) ?? visible[0] ?? null;

  async function save(event: FormEvent<HTMLFormElement>) {
    event.preventDefault();
    if (!current) return;
    const form = new FormData(event.currentTarget);
    const nextState = String(form.get("state") ?? "");
    const justification = String(form.get("justification") ?? "");
    const note = String(form.get("note") ?? "").trim();
    setPending(true);
    setError(null);
    const response = await fetch(`/api/findings/${current.id}/triage`, {
      method: "POST",
      headers: { "content-type": "application/json" },
      body: JSON.stringify({
        state: nextState,
        justification: nextState === "not_affected" ? justification : null,
        note: note.length === 0 ? null : note,
      }),
    });
    const body = (await response.json().catch(() => null)) as { error?: { message?: string } } | null;
    setPending(false);
    if (!response.ok) {
      setError(body?.error?.message ?? "Could not save the triage decision.");
      return;
    }
    setHistory(null);
    router.refresh();
  }

  async function loadHistory(id: number) {
    setSelected(id);
    setError(null);
    const response = await fetch(`/api/findings/${id}/history`);
    const body = (await response.json().catch(() => null)) as { history?: ApiHistory[]; error?: { message?: string } } | null;
    if (!response.ok) {
      setError(body?.error?.message ?? "Could not load history.");
      return;
    }
    setHistory(body?.history ?? []);
  }

  return (
    <section className="rounded-lg border border-zinc-200">
      <div className="flex flex-wrap items-center justify-between gap-2 border-b border-zinc-200 px-4 py-2">
        <h2 className="font-medium">Findings</h2>
        <div className="flex flex-wrap items-center gap-2 text-zinc-500">
          <label>
            Severity
            <select className="ml-1 rounded-md border border-zinc-200 px-1 py-0.5 text-zinc-800" value={severity} onChange={(event) => setSeverity(event.target.value)}>
              <option value="all">All</option>
              {severities.map((item) => (
                <option key={item} value={item}>
                  {label(item)}
                </option>
              ))}
            </select>
          </label>
          <label>
            State
            <select className="ml-1 rounded-md border border-zinc-200 px-1 py-0.5 text-zinc-800" value={state} onChange={(event) => setState(event.target.value)}>
              <option value="all">All</option>
              {states.map((item) => (
                <option key={item} value={item}>
                  {label(item)}
                </option>
              ))}
            </select>
          </label>
          <label className="flex items-center gap-1">
            <input checked={hideSuppressed} type="checkbox" onChange={(event) => setHideSuppressed(event.target.checked)} />
            Hide suppressed
          </label>
        </div>
      </div>
      {error ? <p className="mx-4 mt-3 rounded-md bg-rose-50 px-3 py-2 text-rose-800">{error}</p> : null}
      {visible.length === 0 ? (
        <p className="px-4 py-3 text-zinc-500">No findings match this filter.</p>
      ) : (
        <ul>
          {visible.map((finding) => (
            <li className={`border-t border-zinc-100 px-4 py-2 ${current?.id === finding.id ? "bg-zinc-50" : ""}`} key={finding.id}>
              <button className="flex w-full items-start justify-between gap-3 text-left" type="button" onClick={() => void loadHistory(finding.id)}>
                <span className="min-w-0">
                  <span className="block font-medium">{finding.vulnerability_id}</span>
                  <span className="block truncate text-zinc-500">{finding.component_identity}</span>
                </span>
                <span className="flex shrink-0 items-center gap-2">
                  <SeverityPill severity={finding.severity} />
                  <span className="text-zinc-500">{label(finding.state)}</span>
                </span>
              </button>
            </li>
          ))}
        </ul>
      )}
      {current ? (
        <form className="space-y-2 border-t border-zinc-200 px-4 py-3" key={current.id} onSubmit={save}>
          <p className="font-medium">Triage {current.vulnerability_id}</p>
          <div className="grid gap-2 sm:grid-cols-2">
            <label>
              State
              <select className="mt-1 w-full rounded-md border border-zinc-300 px-2 py-1.5" defaultValue={current.state} name="state">
                {states.map((item) => (
                  <option key={item} value={item}>
                    {label(item)}
                  </option>
                ))}
              </select>
            </label>
            <label>
              Justification
              <select className="mt-1 w-full rounded-md border border-zinc-300 px-2 py-1.5" defaultValue={current.justification ?? "code_not_present"} name="justification">
                {justifications.map((item) => (
                  <option key={item} value={item}>
                    {label(item)}
                  </option>
                ))}
              </select>
            </label>
          </div>
          <label className="block">
            Note
            <textarea className="mt-1 w-full rounded-md border border-zinc-300 px-2 py-1.5" defaultValue={current.note ?? ""} name="note" rows={2} />
          </label>
          <p className="text-zinc-500">Not affected needs a justification. False positive needs a note.</p>
          <button className="rounded-md border border-zinc-200 px-3 py-1.5 hover:bg-zinc-50 disabled:opacity-60" disabled={pending} type="submit">
            {pending ? "Saving…" : "Save triage"}
          </button>
          {history && current.id === selected ? (
            <ul className="border-t border-zinc-100 pt-2">
              {history.length === 0 ? <li className="text-zinc-500">No triage history yet.</li> : null}
              {history.map((entry, index) => (
                <li className="py-1 text-zinc-600" key={`${entry.at}-${index}`}>
                  {new Date(entry.at * 1000).toLocaleString()} · {label(entry.from_state)} → {label(entry.to_state)}
                  {entry.justification ? ` · ${label(entry.justification)}` : ""}
                  {entry.note ? ` · ${entry.note}` : ""}
                </li>
              ))}
            </ul>
          ) : null}
        </form>
      ) : null}
    </section>
  );
}

function SeverityPill({ severity }: { severity: string }) {
  const tone =
    severity === "critical"
      ? "bg-rose-50 text-rose-700"
      : severity === "high"
        ? "bg-orange-50 text-orange-700"
        : severity === "medium"
          ? "bg-amber-50 text-amber-800"
          : severity === "low"
            ? "bg-yellow-50 text-yellow-800"
            : "bg-zinc-100 text-zinc-600";
  return <span className={`rounded-full px-2 py-0.5 text-xs font-medium ${tone}`}>{label(severity)}</span>;
}

function label(value: string) {
  return value.replaceAll("_", " ");
}
