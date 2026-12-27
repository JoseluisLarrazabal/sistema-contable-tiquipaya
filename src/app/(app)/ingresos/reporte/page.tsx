import { Suspense } from "react";
import { InformeMovimientos } from "@/components/informe-movimientos";

export const metadata = { title: "Otros ingresos por periodo" };

export default function Page({ searchParams }: PageProps<"/ingresos/reporte">) {
  return (
    <Suspense fallback={null}>
      <InformeMovimientos tipo="ingresos" searchParams={searchParams} />
    </Suspense>
  );
}
