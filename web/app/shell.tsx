import type { ReactNode } from "react";

export function AppShell({ api, active = "projects", children }: { api: string; active?: "projects" | "catalog"; children: ReactNode }) {
  return (
    <div className="flex h-screen bg-[#f5f6f8] text-[13px] text-zinc-900">
      <aside className="flex w-60 shrink-0 flex-col border-r border-zinc-200 bg-white">
        <div className="flex items-center gap-2 px-4 py-3">
          <span className="text-sm font-semibold tracking-wide">DEPSIG</span>
          <span className="flex-1" />
          <span className="rounded p-1.5 text-zinc-500" aria-hidden="true">
            <SearchIcon />
          </span>
        </div>
        <nav className="px-3 py-2">
          <p className="px-2 pb-2 text-[11px] font-medium tracking-wide text-zinc-400">Workspace</p>
          <a className={`flex items-center gap-2 rounded-md px-2 py-1.5 ${active === "projects" ? "bg-zinc-100 font-medium" : "hover:bg-zinc-50"}`} href="/">
            <LayersIcon />
            Projects
          </a>
          <a className={`mt-1 flex items-center gap-2 rounded-md px-2 py-1.5 ${active === "catalog" ? "bg-zinc-100 font-medium" : "hover:bg-zinc-50"}`} href="/catalog">
            <CatalogIcon />
            Catalog
          </a>
        </nav>
        <div className="mt-auto border-t border-zinc-200 px-4 py-3 text-zinc-500">
          <div className="flex items-center justify-between">
            <span>API</span>
            <span className="rounded bg-zinc-900 px-1.5 py-0.5 text-[10px] font-medium text-white">Local</span>
          </div>
          <p className="mt-1 text-[11px]">{api}</p>
        </div>
      </aside>
      <main className="min-w-0 flex-1 p-3">
        <section className="flex h-full min-h-0 flex-col overflow-hidden rounded-xl border border-zinc-200 bg-white shadow-sm">
          {children}
        </section>
      </main>
    </div>
  );
}

function SearchIcon() {
  return (
    <svg aria-hidden="true" className="h-4 w-4" fill="none" stroke="currentColor" strokeWidth="1.8" viewBox="0 0 24 24">
      <circle cx="11" cy="11" r="6" />
      <path d="M20 20l-3.5-3.5" />
    </svg>
  );
}

function CatalogIcon() {
  return (
    <svg aria-hidden="true" className="h-4 w-4" fill="none" stroke="currentColor" strokeWidth="1.8" viewBox="0 0 24 24">
      <path d="M6 4h12v16H6z" />
      <path d="M9 8h6M9 12h6M9 16h4" />
    </svg>
  );
}

function LayersIcon() {
  return (
    <svg aria-hidden="true" className="h-4 w-4" fill="none" stroke="currentColor" strokeWidth="1.8" viewBox="0 0 24 24">
      <path d="M12 3l9 5-9 5-9-5 9-5z" />
      <path d="M3 12l9 5 9-5" />
      <path d="M3 17l9 5 9-5" />
    </svg>
  );
}
