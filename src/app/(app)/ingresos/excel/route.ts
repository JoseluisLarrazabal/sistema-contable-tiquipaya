import type { NextRequest } from "next/server";
import fs from "node:fs";
import path from "node:path";
import writeExcelFile from "write-excel-file/node";
import type { Row } from "write-excel-file/node";
import { entregarExcel, respuestaTexto } from "@/lib/descarga";
import { esFechaReal } from "@/lib/cobro-entrada";
import { obtenerContexto } from "@/lib/sesion";
import { crearCliente } from "@/lib/supabase/server";
import { texto, num, fecha } from "@/lib/reportes-excel";
const cant = (n: number, negrita = false) => ({ value: Math.round(n * 10_000) / 10_000, type: Number, format: "#,##0.####", align: "right" as const, ...(negrita && { fontWeight: "bold" as const }) });

export async function GET(request: NextRequest) {
  const ctx = await obtenerContexto();
  if (ctx.tipo === "anonimo") return respuestaTexto("Inicia sesión para descargar el reporte.", 401);
  if (ctx.tipo === "sin_acceso" || !["ADM", "CON", "AUX"].includes(ctx.rol)) return respuestaTexto("Tu rol no tiene acceso.", 403);

  const q = request.nextUrl.searchParams;
  const desde = q.get("desde") ?? "";
  const hasta = q.get("hasta") ?? "";
  const concepto = q.get("concepto") ?? "";
  if (!esFechaReal(desde) || !esFechaReal(hasta)) return respuestaTexto("Período no válido.", 400);
  if (desde > hasta) return respuestaTexto("La fecha inicial no puede ser posterior a la final.", 400);

  const supabase = await crearCliente();
  const { data, error } = await supabase.rpc("ingresos_por_periodo", { p_desde: desde, p_hasta: hasta });
  if (error) {
    console.error(`ingresos excel: ${error.code ?? ""} ${error.message}`);
    return respuestaTexto("No se pudo generar el archivo. Intenta de nuevo.", 500);
  }
  let filas = ((data ?? []) as { total: number | string; cantidad?: number | string | null; concepto: string; created_at: string; serie: string; numero: number; pagador: string }[]).map((r) => ({ ...r, total: Number(r.total), cantidad: r.cantidad != null ? Number(r.cantidad) : 1 }));
  if (concepto) filas = filas.filter((r) => r.concepto === concepto);

  // Agrupado por concepto, como la hoja de trabajo.
  const grupos = Object.values(filas.reduce<Record<string, { concepto: string; items: typeof filas; total: number; cantidad: number }>>((acc, r) => {
    const g = acc[r.concepto] ?? (acc[r.concepto] = { concepto: r.concepto, items: [], total: 0, cantidad: 0 });
    g.items.push(r);
    g.total += Math.round(r.total * 100);
    g.cantidad += r.cantidad ?? 1;
    return acc;
  }, {})).sort((a, b) => a.concepto.localeCompare(b.concepto));

  const totalCentavos = filas.reduce((s, r) => s + Math.round(r.total * 100), 0);

  const rows: Row[] = [];
  rows.push([texto("SINDICATO TIQUIPAYA", true)]);
  rows.push([texto("Otros ingresos por período", true)]);
  rows.push([texto(`Desde ${desde} hasta ${hasta}${concepto ? ` · Concepto: ${concepto}` : ""}`)]);
  rows.push([]);
  rows.push([texto("Fecha", true), texto("N.º", true), texto("Pagador", true), texto("Concepto", true), texto("Cantidad", true), texto("Total Bs", true)]);

  grupos.forEach((g) => {
    rows.push([texto(g.concepto, true), texto(""), texto(""), texto(""), cant(g.cantidad, true), num(g.total / 100, "#,##0.00", true)]);
    g.items.slice().sort((a, b) => new Date(a.created_at).getTime() - new Date(b.created_at).getTime()).forEach((r) => {
      rows.push([fecha(r.created_at.slice(0, 10)), texto(`${r.serie} ${String(r.numero).padStart(6, "0")}`), texto(r.pagador), texto(r.concepto), cant(r.cantidad ?? 1), num(r.total)]);
    });
  });
  rows.push([texto("Venta total de servicio Bs", true), texto(""), texto(""), texto(""), texto(""), num(totalCentavos / 100, "#,##0.00", true)]);

  let imageBuffer: Buffer | null = null;
  try { imageBuffer = fs.readFileSync(path.join(process.cwd(), "public", "logo-sindicato.png")); } catch { imageBuffer = null; }

  const buffer = await writeExcelFile(rows, {
    sheet: "Otros ingresos",
    columns: [{ width: 14 }, { width: 12 }, { width: 40 }, { width: 30 }, { width: 10 }, { width: 14 }],
    ...(imageBuffer && { images: [{ content: imageBuffer, contentType: "image/png", width: 100, height: 40, dpi: 72, anchor: { row: 0, column: 0 } }] }),
  }).toBuffer();

  return entregarExcel(await crearCliente(), buffer, `otros-ingresos_${desde}_${hasta}.xlsx`);
}
