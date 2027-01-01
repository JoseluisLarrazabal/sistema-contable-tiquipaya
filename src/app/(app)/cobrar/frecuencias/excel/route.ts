import type { NextRequest } from "next/server";
import writeExcelFile from "write-excel-file/node";
import { entregarExcel, respuestaTexto } from "@/lib/descarga";
import { formatearFecha } from "@/lib/buscar";
import { fechaReal, hoyIso } from "@/lib/fechas";
import { avisoAnteriores, inicioEnCurso, leerFiltro, leerVista, type ReporteFrecuencias } from "@/lib/frecuencias";
import { hojaPendientes } from "@/lib/frecuencias-excel";
import { LECTURA } from "@/lib/menu";
import { obtenerContexto } from "@/lib/sesion";
import { crearCliente } from "@/lib/supabase/server";

// «Falta pagar» en .xlsx. «desde» y «hasta» son los que la pantalla ya resolvió (sin «desde», todo): aquí no se vuelve a decidir el periodo.
export async function GET(request: NextRequest) {
  const ctx = await obtenerContexto();
  if (ctx.tipo === "anonimo") return respuestaTexto("Inicia sesión para descargar la lista.", 401);
  // Los mismos roles que pueden anotar una descarga en la bitácora.
  if (ctx.tipo === "sin_acceso" || !LECTURA.includes(ctx.rol)) return respuestaTexto("Tu rol no puede descargar esta lista.", 403);

  const q = request.nextUrl.searchParams;
  const vista = leerVista(q.get("v"));
  const filtro = leerFiltro(q.get("f"));
  const desde = q.get("desde") || null;
  const hasta = q.get("hasta") ?? "";
  if (!fechaReal(hasta) || (desde && (!fechaReal(desde) || desde > hasta))) return respuestaTexto("El periodo no es válido.", 400);

  const supabase = await crearCliente();
  const leer = (p_desde: string | null) => supabase.rpc(vista === "hojas" ? "hojas_reporte" : "frecuencias_reporte", { p_desde, p_hasta: hasta });
  const inicio = inicioEnCurso(hoyIso());
  const [r, t] = await Promise.all([leer(desde), desde === inicio ? leer(null) : null]);
  const falla = r.error ?? t?.error;
  if (falla) {
    if (falla.code === "42501") return respuestaTexto("Tu rol no tiene acceso a esta lista.", 403);
    console.error(`falta pagar excel ${vista}: ${falla.code} ${falla.message}`);
    return respuestaTexto("No se pudo generar el archivo. Intenta de nuevo.", 500);
  }
  // Lo anterior no se esconde en silencio: como en la hoja.
  const aviso = t ? avisoAnteriores(t.data as ReporteFrecuencias, filtro) : desde && desde > inicio ? `No incluye lo anterior al ${formatearFecha(desde)}.` : null;
  const hoja = hojaPendientes(r.data as ReporteFrecuencias, vista, filtro, ctx.orgNombre, (q.get("q") ?? "").trim().slice(0, 100), aviso);
  const buffer = await writeExcelFile(hoja.filas, { sheet: hoja.nombre, columns: hoja.anchos.map((width) => ({ width })), orientation: "landscape" as const }).toBuffer();
  return entregarExcel(await crearCliente(), buffer, `falta-pagar-${vista}-${filtro}_${hoyIso()}.xlsx`);
}
