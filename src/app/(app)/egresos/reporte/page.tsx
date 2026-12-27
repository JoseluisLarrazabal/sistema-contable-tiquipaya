import { Suspense } from "react";
import { InformeMovimientos } from "@/components/informe-movimientos";

export const metadata = { title: "Egresos por periodo" };

export default function Page({ searchParams }: PageProps<"/egresos/reporte">) {
  return (
    <Suspense fallback={null}>
      <InformeMovimientos tipo="egresos" searchParams={searchParams} />
    </Suspense>
  );
}
