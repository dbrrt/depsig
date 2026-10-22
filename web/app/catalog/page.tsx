import { CatalogImport } from "../catalog-import";
import { apiHost } from "../depsig";
import { AppShell } from "../shell";

export const dynamic = "force-dynamic";

export default function CatalogPage() {
  return (
    <AppShell api={apiHost()} active="catalog">
      <CatalogImport />
    </AppShell>
  );
}
