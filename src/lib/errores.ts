import { formatearFecha } from "./buscar.ts";
import { aCentavos, formatearMonto } from "./dinero.ts";

export const MENSAJE_GENERICO = "No se pudo guardar. Intenta de nuevo; si se repite, avisa a soporte.";

// Traduce el error de una RPC de Postgres/PostgREST a un mensaje para la persona. `esperado` = regla de negocio o permiso (no se registra en el log).
export function mensajeDeError(e: { code?: string | null; message?: string }): { mensaje: string; esperado: boolean } {
  const c = e.code ?? "";
  if (c === "P0001" || c === "P0002") return { mensaje: e.message ? presentar(delMes(e.message)) : MENSAJE_GENERICO, esperado: true };
  if (c === "42501") return { mensaje: "No tienes permiso para hacer esto.", esperado: true };
  if (c.startsWith("PGRST30")) return { mensaje: "Tu sesión terminó. Sal y vuelve a entrar.", esperado: true };
  if (c === "40P01") return { mensaje: "Otra persona estaba guardando lo mismo. No se guardó nada: vuelve a intentar.", esperado: true };
  return { mensaje: MENSAJE_GENERICO, esperado: false };
}

// «el periodo de la fecha 2026-12-21 está en_revision» sale de la base con la fecha ISO y el nombre interno del estado.
const delMes = (m: string) => m.replace(/(periodo de la fecha )(\d{4}-\d{2}-\d{2}) está (en_revision|cerrado)/,
  (_, antes, fecha, estado) => `${antes}${formatearFecha(fecha)} está ${estado === "cerrado" ? "cerrado" : "en revisión"}`);

// La base nombra por dentro los usos de un concepto («(uso «hoja»)»): en pantalla se quita o se dice en palabras.
export const sinInternos = (t: string) => t.replace(/ \(uso «\w+»\)/g, "")
  .replace("con uso «deuda_entrada» o «deuda_salida»", "con el uso «Deudas: dinero que entra» o «Deudas: dinero que sale»");

// Las reglas de la base salen en minúscula, sin punto, con fechas AAAA-MM-DD e importes «Bs 35.00»: se les da forma solo aquí.
// Quien compare el texto después (traducir() y los regex de las acciones) recibe ya esta forma.
function presentar(m: string) {
  const t = sinInternos(m.trim())
    .replace(/(?<![\w-])(\d{4})-(0[1-9]|1[0-2])-(0[1-9]|[12]\d|3[01])(?![\w-])/g, "$3/$2/$1") // ni códigos ni placas
    .replace(/\b(Bs|USD) (-?\d+)[.,](\d{1,2})(?![.,]?\d)/g, (_, mon, ent, dec) => `${mon} ${formatearMonto(aCentavos(Number(`${ent}.${dec}`)))}`); // lo ya formateado no se toca
  return t.charAt(0).toUpperCase() + t.slice(1) + (/[.!?…:][»")]?$/.test(t) ? "" : ".");
}

// Quita el «recarga los datos» (la pantalla ya lo hizo) y el punto final: quien lo muestra sigue la frase con «. ».
export const sinRecarga = (m: string) => m.replace(/[:.]?\s*Recarga los datos( y (vuelve a registrar|elige otro))?\.?/i, "").trim().replace(/\.$/, "");
