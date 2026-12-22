import { ESCRIBE } from "@/lib/menu";
import { exigirRol } from "@/lib/sesion";
import { PLANTILLA } from "@/lib/apertura-csv";

export async function GET() {
  await exigirRol(...ESCRIBE);
  return new Response(PLANTILLA, {
    headers: { "content-type": "text/csv; charset=utf-8", "content-disposition": 'attachment; filename="saldos_apertura_plantilla.csv"', "cache-control": "no-store" },
  });
}
