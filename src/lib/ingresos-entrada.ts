import { conCaja } from "./cajas-cobro.ts";
import { aBs, parsearMonto } from "./dinero.ts";
import { bienFormado, colapsar, MALOS, MALOS_GLOSA, MAX_IMPORTE, MIN_IMPORTE, s } from "./egresos-entrada.ts";
import { UUID } from "./socios-entrada.ts";
import { esMoneda } from "./tesoreria-entrada.ts";

// Entrada del formulario de ingresos. La misma función corre en el navegador (aviso temprano) y en el Server Action (frontera de confianza);
// la base de datos decide el precio, el rol y el titular. Quien paga: vehículo, persona registrada o nombre; solo uno de los tres.
export type EntradaIngreso = {
  concepto: string;
  cantidad: string;
  importe: string; // el total que la persona vio: lo escrito (importe libre) o cantidad × tarifa (la pantalla lo calcula)
  fondo: string;
  vehiculo: string; // id, o ""
  persona: string; // id, o ""
  pagador: string; // nombre libre
  glosa: string;
  respaldo: string;
  moneda: string; // BOB o USD; en dólares solo un concepto de importe libre
  gestion: string; // solo en cuota sindical y Pro-Canastón; "" en lo demás
  caja: string; // código de la caja donde entra; "" la habitual
};
export const VACIA_INGRESO: EntradaIngreso = { concepto: "", cantidad: "1", importe: "", fondo: "", vehiculo: "", persona: "", pagador: "", glosa: "", respaldo: "", moneda: "BOB", gestion: "", caja: "" };

// Qué se envía: al editar, lo calculado con el catálogo de hoy; en cualquier otra fase (enviando, pendiente, hecho), lo guardado en el primer envío,
// porque la misma clave con otros datos el servidor la rechaza aunque el cobro ya exista.
export const entradaAEnviar = <T>(enEdicion: boolean, guardada: T, calculada: T): T => (enEdicion ? calculada : guardada); // genérica: también la usa /cobrar
// Solo quien puede elegir fondo (importe libre y no AUX) envía el suyo; el resto, el del concepto (el servidor lo exige).
export const fondoAEnviar = (eligeFondo: boolean, elegido: string, delConcepto: string | null): string => (eligeFondo ? elegido : (delConcepto ?? ""));

export const REPOSICION = "10016"; // reposición de material: la glosa dice qué se repuso

export type ValidadaIngreso = { ok: true; datos: Record<string, unknown>; importe: number } | { ok: false; error: string; campo: string };
const mal = (campo: string, error: string): ValidadaIngreso => ({ ok: false, campo, error });

export function validarIngreso(e: EntradaIngreso): ValidadaIngreso {
  const concepto = s(e.concepto).trim();
  if (!concepto || concepto.length > 40) return mal("concepto", "Elige el concepto.");
  const moneda = e.moneda ?? "BOB"; // una pestaña abierta desde antes no la envía
  if (!esMoneda(moneda)) return mal("moneda", "Elige la moneda: bolivianos o dólares.");
  const cant = s(e.cantidad).trim();
  if (!/^\d{1,3}$/.test(cant) || Number(cant) < 1) return mal("cantidad", "La cantidad es un número entero de 1 a 999.");
  const importe = parsearMonto(s(e.importe));
  if (importe === null || importe <= 0) return mal("importe", "El importe debe ser un monto como 120, 120,50 o 1.234,00.");
  if (importe < MIN_IMPORTE) return mal("importe", "El importe mínimo es 0,10: el recibo no podría escribirlo en letras.");
  if (importe > MAX_IMPORTE) return mal("importe", "El importe no puede pasar de 999.999,99: el recibo no podría escribirlo en letras.");
  const vehiculo = s(e.vehiculo).trim();
  const persona = s(e.persona).trim();
  if ((vehiculo && !UUID.test(vehiculo)) || (persona && !UUID.test(persona))) return mal("pagador", "Elige de nuevo a quien paga.");
  const nombre = colapsar(s(e.pagador));
  if ((vehiculo ? 1 : 0) + (persona ? 1 : 0) + (nombre ? 1 : 0) !== 1) return mal("pagador", "Indica quién paga: busca la placa o el nombre, o escribe un nombre.");
  if (!vehiculo && !persona) {
    if (nombre.length > 200) return mal("pagador", "El nombre admite hasta 200 caracteres.");
    if (MALOS.test(s(e.pagador).replace(/[ \t\n\v\f\r]+/g, " ")) || !bienFormado(s(e.pagador))) return mal("pagador", "El nombre contiene caracteres no permitidos.");
  }
  const glosa = s(e.glosa).trim();
  if (glosa.length > 500) return mal("glosa", "La glosa admite hasta 500 caracteres.");
  if (MALOS_GLOSA.test(s(e.glosa)) || !bienFormado(s(e.glosa))) return mal("glosa", "La glosa contiene caracteres no permitidos.");
  if (concepto === REPOSICION && !glosa) return mal("glosa", "Escribe qué se repuso.");
  const respaldo = s(e.respaldo).trim();
  if (respaldo.length > 200) return mal("respaldo", "El respaldo admite hasta 200 caracteres.");
  if (MALOS.test(s(e.respaldo)) || !bienFormado(s(e.respaldo))) return mal("respaldo", "El respaldo contiene caracteres no permitidos.");
  const fondo = s(e.fondo).trim();
  if (fondo.length > 20) return mal("fondo", "Elige el fondo de la lista.");

  const gestion = s(e.gestion).trim();
  if (gestion && !/^\d{4}$/.test(gestion)) return mal("gestion", "Elige la gestión de la lista.");

  // «fondo» va siempre (null = sin fondo): el servidor distingue «no elegí fondo» de «esta pantalla no conoce el fondo del concepto».
  const datos: Record<string, unknown> = {
    concepto, cantidad: Number(cant), importe: aBs(importe), fondo: fondo || null, ...(moneda === "USD" ? { moneda: "USD" } : {}),
    ...(glosa ? { glosa } : {}), ...(respaldo ? { respaldo } : {}), ...(gestion ? { gestion: Number(gestion) } : {}), ...conCaja(e.caja),
    ...(vehiculo ? { vehiculo_id: vehiculo } : persona ? { persona_id: persona } : { pagador: nombre }),
  };
  return { ok: true, datos, importe };
}

// El efectivo es opcional (solo sirve para el vuelto), pero escrito y destino caja tiene que alcanzar, como en Cobrar.
// Un reintento no se traba: ese cobro ya se envió. «total» y «falta», en centavos de la moneda de la caja.
export function efectivoNoAlcanza(e: { texto: string; total: number; aCaja: boolean; reintento: boolean }): { falta: number | null } | null {
  if (e.reintento || !e.aCaja || e.texto.trim() === "") return null;
  const efectivo = parsearMonto(e.texto);
  if (efectivo === null) return { falta: null };
  return efectivo < e.total ? { falta: e.total - efectivo } : null;
}
