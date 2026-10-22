import type { Metadata } from "next";
import "./globals.css";

export const metadata: Metadata = {
  title: "Projects · depsig",
  description: "Browse project versions and their bills of materials.",
};

export default function RootLayout({ children }: Readonly<{ children: React.ReactNode }>) {
  return (
    <html lang="en">
      <body>{children}</body>
    </html>
  );
}
