export function projectPath(name: string, version: string) {
  return `/projects/${encodeURIComponent(name)}/${encodeURIComponent(version)}`;
}
