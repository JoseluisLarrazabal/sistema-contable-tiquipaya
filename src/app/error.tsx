"use client";

import { PantallaError } from "@/components/pantalla-error";

export default function Error(props: { error: Error & { digest?: string }; retry: () => void }) {
  return <main className="view"><PantallaError {...props} /></main>;
}
