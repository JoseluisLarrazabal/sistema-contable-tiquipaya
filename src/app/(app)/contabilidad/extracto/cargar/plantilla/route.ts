import { ESCRIBE } from "@/lib/menu";
import { obtenerContexto } from "@/lib/sesion";
import { PLANTILLA } from "@/lib/extracto-csv";

const sinCache = { "Cache-Control": "no-store" };
const texto = (mensaje: string, status: number) => new Response(mensaje, { status, headers: { "Content-Type": "text/plain; charset=utf-8", ...sinCache } });

// Plantilla con movimientos ficticios. La baja quien ya puede cargar extractos, y sirve a la vez para ver el formato de las columnas.
export async function GET() {
  const ctx = await obtenerContexto();
  if (ctx.tipo === "anonimo") return texto("Inicia sesión para bajar la plantilla.", 401);
  if (ctx.tipo === "sin_acceso" || !ESCRIBE.includes(ctx.rol)) return texto("Tu rol no puede cargar extractos.", 403);
  return new Response(PLANTILLA, {
    headers: {
      "Content-Type": "text/csv; charset=utf-8",
      "Content-Disposition": 'attachment; filename="plantilla-extracto-bancario.csv"',
      ...sinCache,
    },
  });
}
