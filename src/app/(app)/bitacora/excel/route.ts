import type { NextRequest } from "next/server";
import writeExcelFile from "write-excel-file/node";
import { argumentos, busquedaParaArchivo, cambioParaArchivo, leerFiltros, marca, periodo, queHizo, textoCambio, TIPOS, type Fila, type Opciones, type Pagina, type Resumen } from "@/lib/bitacora";
import { formatearFecha, formatearPlaca } from "@/lib/buscar";
import { entregarExcel, respuestaTexto } from "@/lib/descarga";
import { mensajeDeError } from "@/lib/errores";
import { hoyIso } from "@/lib/fechas";
import { BITACORA } from "@/lib/menu";
import { fecha, num, texto } from "@/lib/reportes-excel";
import { obtenerContexto } from "@/lib/sesion";
import { crearCliente } from "@/lib/supabase/server";

const TOPE = 5000;
const POR_CONSULTA = 1000;
const COLUMNAS: [string, number][] = [["Fecha", 11], ["Hora", 9], ["Persona", 28], ["Qué hizo", 52], ["Marca", 16], ["Concepto", 40], ["Socio o beneficiario", 30], ["Placa", 11],
  ["Caja", 28], ["Importe", 12], ["Moneda", 8], ["Fecha contable", 14], ["Talonario y cobrador", 24], ["Motivo", 30], ["Autorizó", 24], ["Datos", 70]];

const fila = (x: Fila) => [
  fecha(x.fecha), texto(x.hora), texto(x.usuario), texto(queHizo(x)), texto(marca(x)), texto(x.concepto), texto(x.persona), texto(x.placa && formatearPlaca(x.placa)),
  texto(x.caja), num(x.importe), texto(x.importe != null ? (x.moneda === "USD" ? "USD" : "Bs") : ""), x.fecha_contable ? fecha(x.fecha_contable) : texto(""),
  texto([x.talonario && "del talonario", x.cobrado_por && `cobró ${x.cobrado_por}`].filter(Boolean).join(" · ")), texto(x.motivo), texto(x.autorizado_por),
  // 32.000: una celda de Excel no admite más.
  texto((x.cambios ?? []).map(cambioParaArchivo).map((c) => `${c.campo}: ${textoCambio(x.accion!, c)}`).join("; ").slice(0, 32000)),
];

// Lo mismo que se está viendo, hasta 5.000 filas. Mismo control que la página; la base vuelve a exigir el rol.
export async function GET(request: NextRequest) {
  const ctx = await obtenerContexto();
  if (ctx.tipo === "anonimo") return respuestaTexto("Inicia sesión para descargar la bitácora.", 401);
  if (ctx.tipo === "sin_acceso" || !BITACORA.includes(ctx.rol)) return respuestaTexto("Tu rol no tiene acceso a la bitácora.", 403);
  const hoy = hoyIso();
  const { filtros: f, errores } = leerFiltros(Object.fromEntries(request.nextUrl.searchParams), hoy);
  if (errores.length) return respuestaTexto(errores.join(" "), 400);
  const args = argumentos(f, hoy);
  const fallo = (e: { code: string; message: string }) => {
    if (e.code === "P0001") return respuestaTexto(mensajeDeError(e).mensaje, 400);
    console.error(`bitacora excel: ${e.code} ${e.message}`);
    return respuestaTexto("No se pudo generar el archivo. Acorta las fechas o intenta de nuevo.", 500);
  };

  // Un cliente por consulta: el plazo de cada uno cuenta desde la primera, y todas juntas lo agotarían.
  const [op, res] = await Promise.all([(await crearCliente()).rpc("actividad_opciones"), (await crearCliente()).rpc("actividad_resumen", args)]);
  if (op.error) return fallo(op.error);
  if (res.error) return fallo(res.error);
  const filas: Fila[] = [];
  let cursor: string | null = null;
  do {
    const r: { data: unknown; error: { code: string; message: string } | null } =
      await (await crearCliente()).rpc("actividad", { ...args, p_cursor: cursor, p_limite: POR_CONSULTA });
    if (r.error) return fallo(r.error);
    const pagina = r.data as Pagina;
    filas.push(...pagina.filas);
    cursor = pagina.siguiente;
  } while (cursor && filas.length < TOPE);

  const { total } = res.data as Resumen;
  const { desde, hasta } = periodo(f, hoy);
  const persona = f.usuario && (op.data as Opciones).personas.find((p) => p.id === f.usuario)?.correo;
  const filtros = [desde ? `Del ${formatearFecha(desde)} al ${formatearFecha(hasta)}` : `Hasta el ${formatearFecha(hasta)}`, persona && `Persona: ${persona}`,
    f.tipo && (f.tipo.startsWith("m:") ? `Cambios de datos en ${f.tipo.slice(2)}` : TIPOS[f.tipo as keyof typeof TIPOS]), f.q && `Búsqueda: «${busquedaParaArchivo(f.q)}»`].filter(Boolean);
  const cuantas = cursor ? `Trae los ${filas.length.toLocaleString("es-BO")} registros más recientes de ${total.toLocaleString("es-BO")}. Acorta las fechas para descargar los demás.`
    : `${filas.length.toLocaleString("es-BO")} ${filas.length === 1 ? "registro" : "registros"}.`;
  const hoja = [[texto("Bitácora", true)], [texto(ctx.orgNombre)], [texto(filtros.join(" · "))], [texto(cuantas, !!cursor)],
    [texto("Datos personales: el carnet va enmascarado; teléfonos, direcciones y fechas de nacimiento no se incluyen.")], [],
    COLUMNAS.map(([h]) => texto(h, true)), ...filas.map(fila)];
  const buffer = await writeExcelFile(hoja, { sheet: "Bitácora", columns: COLUMNAS.map(([, width]) => ({ width })), orientation: "landscape" as const, stickyRowsCount: 7 }).toBuffer();
  return entregarExcel(await crearCliente(), buffer, `bitacora_${hoy}.xlsx`);
}
