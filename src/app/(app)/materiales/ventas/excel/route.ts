import type { NextRequest } from "next/server";
import fs from "node:fs";
import path from "node:path";
import writeExcelFile from "write-excel-file/node";
import { entregarExcel, respuestaTexto } from "@/lib/descarga";
import { esFechaReal } from "@/lib/cobro-entrada";
import { obtenerContexto } from "@/lib/sesion";
import { crearCliente } from "@/lib/supabase/server";
import { texto, num, fecha } from "@/lib/reportes-excel";

const cant = (n: number, negrita = false) => ({ value: Math.round(n * 10_000) / 10_000, type: Number, format: "#,##0.####", align: "right" as const, ...(negrita && { fontWeight: "bold" as const }) });

export async function GET(request: NextRequest) {
  const ctx = await obtenerContexto();
  if (ctx.tipo === "anonimo") return respuestaTexto("Inicia sesión para descargar el reporte.", 401);
  if (ctx.tipo === "sin_acceso" || !["ADM", "CON", "VEN", "FIS"].includes(ctx.rol)) return respuestaTexto("Tu rol no tiene acceso.", 403);

  const q = request.nextUrl.searchParams;
  const desde = q.get("desde") ?? "";
  const hasta = q.get("hasta") ?? "";
  const articulo = q.get("articulo") ?? "";
  if (!esFechaReal(desde) || !esFechaReal(hasta)) return respuestaTexto("Período no válido.", 400);
  if (desde > hasta) return respuestaTexto("La fecha inicial no puede ser posterior a la final.", 400);

  const supabase = await crearCliente();
  const { data, error } = await supabase.rpc("materiales_ventas_por_periodo", { p_desde: desde, p_hasta: hasta });
  if (error) {
    console.error(`materiales ventas excel: ${error.code ?? ""} ${error.message}`);
    return respuestaTexto("No se pudo generar el archivo. Intenta de nuevo.", 500);
  }
  let filas = ((data ?? []) as any[]).map((r) => ({ articulo: r.articulo, nombre: r.nombre, fecha: r.fecha, beneficiario: r.beneficiario, cantidad: Number(r.cantidad), valor: Number(r.valor) }));
  if (articulo) filas = filas.filter((r) => r.articulo === articulo);

  const grupos = Object.values(filas.reduce<Record<string, { articulo: string; nombre: string; items: typeof filas; total: number; cantidad: number }>>((acc, r) => {
    const g = acc[r.articulo] ?? (acc[r.articulo] = { articulo: r.articulo, nombre: r.nombre, items: [], total: 0, cantidad: 0 });
    g.items.push(r);
    g.total += Math.round(r.valor * 100);
    g.cantidad += r.cantidad;
    return acc;
  }, {})).sort((a, b) => a.nombre.localeCompare(b.nombre));

  const totalCentavos = filas.reduce((s, r) => s + Math.round(r.valor * 100), 0);

  const rows: any[] = [];
  rows.push([texto("SINDICATO TIQUIPAYA", true)]);
  rows.push([texto("Ventas de materiales por período", true)]);
  rows.push([texto(`Desde ${desde} hasta ${hasta}${articulo ? ` · Artículo: ${articulo}` : ""}`)]);
  rows.push([]);
  rows.push([texto("Fecha", true), texto("Artículo", true), texto("Comprador", true), texto("Cantidad", true), texto("Total Bs", true)]);

  grupos.forEach((g) => {
    rows.push([texto(g.nombre, true), texto(""), texto(""), cant(g.cantidad, true), num(g.total / 100, "#,##0.00", true)]);
    g.items.slice().sort((a, b) => new Date(a.fecha).getTime() - new Date(b.fecha).getTime()).forEach((r) => {
      rows.push([fecha(r.fecha.slice(0, 10)), texto(r.articulo), texto(r.beneficiario ?? "—"), cant(r.cantidad), num(r.valor)]);
    });
  });
  rows.push([texto("Venta total Bs", true), texto(""), texto(""), texto(""), num(totalCentavos / 100, "#,##0.00", true)]);

  let imageBuffer: Buffer | null = null;
  try { imageBuffer = fs.readFileSync(path.join(process.cwd(), "public", "logo-sindicato.png")); } catch { imageBuffer = null; }

  const buffer = await writeExcelFile(rows, {
    sheet: "Ventas materiales",
    columns: [{ width: 14 }, { width: 24 }, { width: 40 }, { width: 10 }, { width: 14 }],
    ...(imageBuffer && { images: [{ content: imageBuffer, contentType: "image/png", width: 100, height: 40, dpi: 72, anchor: { row: 0, column: 0 } }] }),
  }).toBuffer();

  return entregarExcel(await crearCliente(), buffer, `ventas-materiales_${desde}_${hasta}.xlsx`);
}