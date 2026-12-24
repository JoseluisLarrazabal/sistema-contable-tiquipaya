import type { NextRequest } from "next/server";
import writeExcelFile from "write-excel-file/node";
import { descuadrada, hojaCuentas, hojaEstadoCuenta } from "@/lib/cuentas-excel";
import { hoyIso } from "@/lib/fechas";
import { LECTURA } from "@/lib/menu";
import { leerFiltros } from "@/lib/obligaciones-entrada";
import { obtenerContexto } from "@/lib/sesion";
import { crearCliente } from "@/lib/supabase/server";
import type { Ficha, Lista } from "../datos";

const XLSX = "application/vnd.openxmlformats-officedocument.spreadsheetml.sheet";
const sinCache = { "Cache-Control": "no-store" };
const texto = (mensaje: string, status: number) => new Response(mensaje, { status, headers: { "Content-Type": "text/plain; charset=utf-8", ...sinCache } });

// La lista que se está viendo o, con una persona elegida, su estado de cuenta. Mismo control que la página; la base vuelve a exigir el rol.
export async function GET(request: NextRequest) {
  const ctx = await obtenerContexto();
  if (ctx.tipo === "anonimo") return texto("Inicia sesión para descargar las cuentas.", 401);
  if (ctx.tipo === "sin_acceso" || !LECTURA.includes(ctx.rol)) return texto("Tu rol no tiene acceso a las cuentas.", 403);
  const q = leerFiltros(Object.fromEntries(request.nextUrl.searchParams));
  if (q.errores.length) return texto(q.errores[0], 400);

  const supabase = await crearCliente();
  const r = await supabase.rpc("lista_obligaciones", { p_filtros: { tipo: q.tipo, ...(q.persona ? { persona_id: q.persona } : {}), ...(q.estado ? { estado: q.estado } : {}) } });
  const lista = r.data as Lista;
  const vigentes = r.error || !q.persona ? [] : lista.filas.filter((f) => f.estado !== "anulada");
  const fichas: Ficha[] = [];
  let falla = r.error;
  // Una consulta por deuda, de a diez: un proveedor puede tener cientos.
  for (let i = 0; i < vigentes.length && !falla; i += 10) {
    const tanda = await Promise.all(vigentes.slice(i, i + 10).map((f) => supabase.rpc("ficha_obligacion", { p_id: f.id })));
    falla = tanda.find((f) => f.error)?.error ?? null;
    fichas.push(...tanda.map((f) => f.data as Ficha));
  }
  if (falla) {
    console.error(`cuentas excel: ${falla.code ?? ""} ${falla.message}`);
    return texto("No se pudo generar el archivo. Intenta de nuevo.", 500);
  }
  if (q.persona && !vigentes.length) return texto("Esa persona no tiene deudas vigentes con esos filtros.", 404);
  const mal = descuadrada(lista, fichas);
  if (mal) return texto(`La deuda ${mal.codigo} tiene un recibo sin contabilizar o cambió hace un momento: entra a «Contabilidad», contabiliza lo pendiente y vuelve a descargar.`, 409);
  const hoy = hoyIso();
  const hoja = q.persona
    ? hojaEstadoCuenta(lista, fichas, ctx.orgNombre, lista.filas[0].persona, q.tipo, hoy, q.estado)
    : hojaCuentas(lista, ctx.orgNombre, q.tipo, hoy, q.estado);
  const buffer = await writeExcelFile(hoja.filas, { sheet: hoja.nombre, columns: hoja.anchos.map((width) => ({ width })), ...(hoja.horizontal && { orientation: "landscape" as const }) }).toBuffer();
  return new Response(new Uint8Array(buffer), { headers: { "Content-Type": XLSX, "Content-Disposition": `attachment; filename="${q.persona ? "estado-de-cuenta" : "cuentas"}-${q.tipo}_${hoy}.xlsx"`, ...sinCache } });
}
