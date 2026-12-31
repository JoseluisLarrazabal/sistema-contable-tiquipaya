import type { NextRequest } from "next/server";
import writeExcelFile from "write-excel-file/node";
import { entregarExcel, respuestaTexto } from "@/lib/descarga";
import { descuadrada, hojaCuentas, hojaEstadoCuenta } from "@/lib/cuentas-excel";
import { hoyIso } from "@/lib/fechas";
import { LECTURA } from "@/lib/menu";
import { filtrosRpc, leerFiltros, textoPeriodo } from "@/lib/obligaciones-entrada";
import { obtenerContexto } from "@/lib/sesion";
import { crearCliente } from "@/lib/supabase/server";
import type { Ficha, Lista } from "../datos";

// La lista que se está viendo o, con una persona elegida, su estado de cuenta. Mismo control que la página; la base vuelve a exigir el rol.
export async function GET(request: NextRequest) {
  const ctx = await obtenerContexto();
  if (ctx.tipo === "anonimo") return respuestaTexto("Inicia sesión para descargar las cuentas.", 401);
  if (ctx.tipo === "sin_acceso" || !LECTURA.includes(ctx.rol)) return respuestaTexto("Tu rol no tiene acceso a las cuentas.", 403);
  const q = leerFiltros(Object.fromEntries(request.nextUrl.searchParams));
  if (q.errores.length) return respuestaTexto(q.errores[0], 400);

  const supabase = await crearCliente();
  if (q.persona) q.planes = undefined; // el estado de cuenta de una persona va completo, también con «Planes de pago» puesto
  const r = await supabase.rpc("lista_obligaciones", { p_filtros: filtrosRpc(q) });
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
    return respuestaTexto("No se pudo generar el archivo. Intenta de nuevo.", 500);
  }
  if (q.persona && !vigentes.length) return respuestaTexto("Esa persona no tiene deudas vigentes con esos filtros.", 404);
  const mal = descuadrada(lista, fichas);
  if (mal) return respuestaTexto(`La deuda ${mal.codigo} tiene un recibo sin contabilizar o cambió hace un momento: entra a «Contabilidad», contabiliza lo pendiente y vuelve a descargar.`, 409);
  const hoy = hoyIso();
  // El encabezado nombra la cuenta filtrada, como la hoja impresa.
  const cuenta = q.cuenta ? ((await supabase.from("v_cuentas_deuda").select("nombre").eq("tipo", q.tipo).eq("cuenta_codigo", q.cuenta).maybeSingle()).data?.nombre ?? q.cuenta) : undefined;
  const hoja = q.persona
    ? hojaEstadoCuenta(lista, fichas, ctx.orgNombre, lista.filas[0].persona, q.tipo, hoy, q.estado, textoPeriodo(q), cuenta)
    : hojaCuentas(lista, ctx.orgNombre, q.tipo, hoy, q.estado, textoPeriodo(q), cuenta, q.planes);
  const buffer = await writeExcelFile(hoja.filas, { sheet: hoja.nombre, columns: hoja.anchos.map((width) => ({ width })), ...(hoja.horizontal && { orientation: "landscape" as const }) }).toBuffer();
  return entregarExcel(await crearCliente(), buffer, `${q.persona ? "estado-de-cuenta" : q.planes ? "planes-de-pago" : "cuentas"}-${q.tipo}_${hoy}.xlsx`, q.persona ? lista.filas[0].persona : undefined);
}
