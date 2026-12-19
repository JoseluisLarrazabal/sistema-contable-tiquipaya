import { exigirRol } from "@/lib/sesion";
import { PLANTILLA } from "@/lib/plan-csv";

// Cuentas ficticias con el formato de columnas que acepta la importación; punto y coma y BOM para que Excel en español la abra en columnas.
export async function GET() {
  await exigirRol("CON", "ADM");
  return new Response(PLANTILLA, {
    headers: { "content-type": "text/csv; charset=utf-8", "content-disposition": 'attachment; filename="plan_cuentas_plantilla.csv"', "cache-control": "no-store" },
  });
}
