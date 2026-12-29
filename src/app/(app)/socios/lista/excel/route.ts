import type { NextRequest } from "next/server";
import writeExcelFile from "write-excel-file/node";
import { formatearFecha, formatearPlaca } from "@/lib/buscar";
import { entregarExcel, respuestaTexto } from "@/lib/descarga";
import { hoyIso } from "@/lib/fechas";
import { LECTURA } from "@/lib/menu";
import { texto } from "@/lib/reportes-excel";
import { obtenerContexto } from "@/lib/sesion";
import { ETIQUETA_MODALIDAD } from "@/lib/socios-entrada";
import { crearCliente } from "@/lib/supabase/server";
import { argumentos, ESTADOS, ETIQUETA_ESTADO, leerFiltros, type ListaSocios } from "../filtros";

// Lo mismo que se está viendo, entero. Mismo control que la página; la base vuelve a exigir el rol.
export async function GET(request: NextRequest) {
  const ctx = await obtenerContexto();
  if (ctx.tipo === "anonimo") return respuestaTexto("Inicia sesión para descargar la lista.", 401);
  if (ctx.tipo === "sin_acceso" || !LECTURA.includes(ctx.rol)) return respuestaTexto("Tu rol no tiene acceso a la lista de socios.", 403);
  const f = leerFiltros(Object.fromEntries(request.nextUrl.searchParams));
  const r = await (await crearCliente()).rpc("lista_socios", argumentos(f, null));
  if (r.error) {
    console.error(`lista de socios excel: ${r.error.code} ${r.error.message}`);
    return respuestaTexto("No se pudo generar el archivo. Intenta de nuevo.", 500);
  }
  const hoy = hoyIso();
  const filtros = [f.estado && ESTADOS[f.estado as keyof typeof ESTADOS], f.modalidad && ETIQUETA_MODALIDAD[f.modalidad], f.sinCarnet && "Sin carnet", f.q && `Búsqueda: «${f.q}»`].filter(Boolean);
  const filas = [
    [texto("Socios y vehículos", true)], [texto(ctx.orgNombre)], [texto([`Al ${formatearFecha(hoy)}`, ...filtros].join(" · "))], [],
    ["Nombre", "Código", "Carnet", "Placa", "Modalidad", "Categoría", "Móvil", "Estado"].map((h) => texto(h, true)),
    ...(r.data as ListaSocios).filas.map((x) => [x.nombre, x.codigo, x.carnet ? "Sí" : "Falta", x.placa ? formatearPlaca(x.placa) : "",
      x.modalidad ? (ETIQUETA_MODALIDAD[x.modalidad] ?? x.modalidad) : "", x.categoria, x.movil, `${ETIQUETA_ESTADO[x.estado]}${x.titular_bloqueado ? " · Titular bloqueado" : ""}`].map((v) => texto(v))),
  ];
  const buffer = await writeExcelFile(filas, { sheet: "Socios y vehículos", columns: [36, 14, 9, 13, 14, 24, 8, 28].map((width) => ({ width })), orientation: "landscape" as const, stickyRowsCount: 5 }).toBuffer();
  return entregarExcel(await crearCliente(), buffer, `socios-y-vehiculos_${hoy}.xlsx`);
}
