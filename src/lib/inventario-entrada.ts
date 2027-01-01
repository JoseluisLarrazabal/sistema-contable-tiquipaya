// Forma de la entrada de venta, compra y existencia inicial. Aquí solo se valida que los datos estén completos: precios, existencias y cuentas los decide la base.
import { conCaja } from "./cajas-cobro.ts";
import { aCentavos, formatearMonto, parsearMonto } from "./dinero.ts";
import { UUID } from "./socios-entrada.ts";

export type EntradaVenta = { lineas: string; total: string; persona: string; vehiculo: string; caja: string; respaldo: string; repetida: string }; // respaldo: la boleta, si se cobra en banco; repetida: confirmada para esa caja y boleta
export type EntradaCompra = { forma: string; lineas: string; persona: string; respaldo: string; cuenta: string; vencimiento: string; caja: string };
export type EntradaInicial = { articulo: string; cantidad: string; valor: string; cuenta: string; fondo: string };
// «que»: se corrigen las unidades (conteo) o el valor total de las que hay; «quedan» y «valen» son lo que mostraba la pantalla.
export type EntradaConteo = { que: string; valen: string; articulo: string; contadas: string; quedan: string; valor: string; cuenta: string; fondo: string; motivo: string; respaldo: string };
export type LineaCompra = { articulo: string; cantidad: string; unitario: string; importe: string };

export const VENTA_VACIA: EntradaVenta = { lineas: "{}", total: "", persona: "", vehiculo: "", caja: "", respaldo: "", repetida: "" };
export const COMPRA_VACIA: EntradaCompra = { forma: "contado", lineas: "[]", persona: "", respaldo: "", cuenta: "", vencimiento: "", caja: "" };
export const INICIAL_VACIA: EntradaInicial = { articulo: "", cantidad: "", valor: "", cuenta: "", fondo: "" };
export const CONTEO_VACIO: EntradaConteo = { que: "unidades", valen: "", articulo: "", contadas: "", quedan: "", valor: "", cuenta: "", fondo: "", motivo: "", respaldo: "" };

type Valida = { ok: true; datos: Record<string, unknown> } | { ok: false; campo: string; error: string };
const mal = (campo: string, error: string) => ({ ok: false as const, campo, error });

export const cantidadEntera = (t: string): number | null => (/^\s*\d{1,6}\s*$/.test(t) && Number(t) > 0 ? Number(t) : null);
const centavos = (t: string): number | null => {
  const c = parsearMonto(t);
  return c !== null && c > 0 ? c : null;
};
function json(t: string): unknown {
  try {
    return JSON.parse(t);
  } catch {
    return null;
  }
}
const texto = (v: unknown) => (typeof v === "string" ? v : "");

// {codigo: "2"} -> lo escrito en la pantalla de venta. Lo vacío o en cero no cuenta.
export function leerCantidades(t: string): Record<string, string> {
  const o = json(t);
  if (typeof o !== "object" || o === null || Array.isArray(o)) return {};
  return Object.fromEntries(Object.entries(o).filter((e): e is [string, string] => typeof e[1] === "string"));
}

export function leerLineas(t: string): LineaCompra[] {
  const a = json(t);
  if (!Array.isArray(a)) return [];
  return a.map((x) => ({ articulo: texto(x?.articulo), cantidad: texto(x?.cantidad), unitario: texto(x?.unitario), importe: texto(x?.importe) }));
}

// El costo unitario admite hasta 4 decimales (Bs 100 por 3: 33,3333); en diezmilésimos y con enteros grandes, sin coma flotante.
// «1.000» sigue sin aceptarse: no se sabe si son mil o uno.
// shortcut: con más de 100 unidades hay totales que 4 decimales no alcanzan (300 por Bs 100 da 99,99); si aparece, escribir el total.
function diezmilesimos(texto: string): bigint | null {
  const t = texto.trim();
  if (/^\d+\.\d{3}$/.test(t)) return null;
  const conMiles = /^[1-9]\d{0,2}(\.\d{3})+,\d{1,4}$/.test(t);
  const m = /^(\d{1,12})(?:[.,](\d{1,4}))?$/.exec(conMiles ? t.replaceAll(".", "") : t);
  return m ? BigInt(m[1] + (m[2] ?? "").padEnd(4, "0")) : null;
}

// Cantidad × unitario redondeado a centavos; vacío si falta un dato o el total no entra en un importe.
function totalLinea(cantidad: string, unitario: string): string {
  const q = cantidadEntera(cantidad), u = diezmilesimos(unitario);
  if (!q || u === null) return "";
  const c = Number((BigInt(q) * u + BigInt(50)) / BigInt(100));
  return c > 0 && c < 1e14 ? formatearMonto(c) : "";
}

// El total de la línea se calcula y es lo que se envía. Lo guardado antes de que se pidiera el unitario trae solo el total: mientras no se
// escriba un unitario, no se toca.
export function cambiarLinea(l: LineaCompra, c: Partial<LineaCompra>): LineaCompra {
  const n = { ...l, ...c };
  if (!("unitario" in c) && !l.unitario) return n;
  return { ...n, importe: totalLinea(n.cantidad, n.unitario) };
}

// La confirmación vale para esa caja y esa boleta: si cambia una, se vuelve a preguntar.
export const firmaBoleta = (e: Pick<EntradaVenta, "caja" | "respaldo">) => `${e.caja}|${e.respaldo}`;

export function validarVenta(e: EntradaVenta): Valida {
  const lineas: { articulo: string; cantidad: number }[] = [];
  for (const [articulo, t] of Object.entries(leerCantidades(texto(e?.lineas)))) {
    if (!t.trim() || t.trim() === "0") continue;
    const cantidad = cantidadEntera(t);
    if (cantidad === null) return mal("lineas", "La cantidad es un número entero, como 2.");
    lineas.push({ articulo, cantidad });
  }
  if (lineas.length < 1 || lineas.length > 20) return mal("lineas", "Escribe cuántas unidades se venden (de 1 a 20 artículos).");
  const total = Number(e.total);
  if (!/^\d{1,11}$/.test(texto(e.total)) || total <= 0) return mal("lineas", "Recarga la página e intenta de nuevo.");
  const persona = texto(e.persona), vehiculo = texto(e.vehiculo);
  if ((persona && !UUID.test(persona)) || (vehiculo && !UUID.test(vehiculo))) return mal("persona", "Elige de nuevo al comprador.");
  const respaldo = texto(e.respaldo).trim();
  if (respaldo.length > 200) return mal("respaldo", "El número de boleta admite hasta 200 caracteres.");
  return { ok: true, datos: { lineas, total: total / 100, ...(vehiculo ? { vehiculo_id: vehiculo } : persona ? { persona_id: persona } : {}), ...conCaja(e.caja), ...(respaldo ? { respaldo } : {}), ...(e.repetida && e.repetida === firmaBoleta(e) ? { boleta_repetida: true } : {}) } };
}

export function validarCompra(e: EntradaCompra): Valida {
  if (e?.forma !== "contado" && e?.forma !== "credito") return mal("forma", "Elige si se pagó al contado o queda al crédito.");
  const escritas = leerLineas(texto(e.lineas)).filter((l) => l.articulo || l.cantidad.trim() || l.unitario.trim() || l.importe.trim());
  if (escritas.length < 1 || escritas.length > 20) return mal("lineas", "Agrega de 1 a 20 artículos.");
  const lineas: { articulo: string; cantidad: number; importe: number }[] = [];
  for (const [i, l] of escritas.entries()) {
    const cantidad = cantidadEntera(l.cantidad), importe = centavos(l.importe);
    if (!l.articulo) return mal("lineas", `Línea ${i + 1}: elige el artículo.`);
    if (cantidad === null) return mal("lineas", `Línea ${i + 1}: la cantidad es un número entero mayor que cero.`);
    if (importe === null) return mal("lineas", `Línea ${i + 1}: escribe el costo unitario, como 15, 15,50 o 33,3333.`);
    if (lineas.some((x) => x.articulo === l.articulo)) return mal("lineas", `Línea ${i + 1}: el artículo está repetido; junta las cantidades.`);
    lineas.push({ articulo: l.articulo, cantidad, importe: importe / 100 });
  }
  const persona = texto(e.persona);
  if (persona && !UUID.test(persona)) return mal("persona", "Elige de nuevo al proveedor.");
  const credito = e.forma === "credito";
  if (credito && !persona) return mal("persona", "Al crédito hay que elegir al proveedor de la lista.");
  const respaldo = texto(e.respaldo).trim();
  if (respaldo.length > 200) return mal("respaldo", "El respaldo admite hasta 200 caracteres.");
  if (credito && !e.cuenta) return mal("cuenta", "Elige la cuenta donde queda la deuda.");
  if (credito && e.vencimiento && !/^\d{4}-\d{2}-\d{2}$/.test(e.vencimiento)) return mal("vencimiento", "La fecha de vencimiento no es válida.");
  return {
    ok: true,
    datos: {
      forma: e.forma, lineas, ...(persona ? { persona_id: persona } : {}), ...(respaldo ? { respaldo } : {}),
      ...(credito ? { cuenta: e.cuenta, ...(e.vencimiento ? { vencimiento: e.vencimiento } : {}) } : conCaja(e.caja)),
    },
  };
}

export function validarInicial(e: EntradaInicial): Valida {
  if (!texto(e?.articulo)) return mal("articulo", "Elige el artículo.");
  const cantidad = cantidadEntera(texto(e.cantidad)), valor = centavos(texto(e.valor));
  if (cantidad === null) return mal("cantidad", "Escribe cuántas unidades hay: un número entero mayor que cero.");
  if (valor === null) return mal("valor", "Escribe cuánto valen en total, como 1500, 1500,50 o 1.234,00.");
  if (!texto(e.cuenta)) return mal("cuenta", "Elige la cuenta de contrapartida.");
  return { ok: true, datos: { articulo: e.articulo, cantidad, valor: valor / 100, cuenta: e.cuenta, ...(e.fondo ? { fondo: e.fondo } : {}) } };
}

// Cero también es un conteo: no queda ninguno. La base avisa si lo que mostraba la pantalla cambió mientras tanto.
export function validarConteo(e: EntradaConteo): Valida {
  if (!texto(e?.articulo)) return mal("articulo", "Elige el artículo.");
  const corrige = e.que === "valor" ? corregirValor(e) : contar(e);
  if (!corrige.ok) return corrige;
  if (!texto(e.cuenta)) return mal("cuenta", "Elige la cuenta del gasto o del ingreso.");
  if (!texto(e.fondo)) return mal("fondo", "Elige el fondo.");
  const motivo = texto(e.motivo).trim(), respaldo = texto(e.respaldo).trim();
  if (!motivo || motivo.length > 200) return mal("motivo", "Escribe el motivo (hasta 200 letras).");
  if (!respaldo || respaldo.length > 200) return mal("respaldo", "Escribe el respaldo: acta, nota o informe (hasta 200 letras).");
  return { ok: true, datos: { articulo: e.articulo, ...corrige.datos, cuenta: e.cuenta, fondo: e.fondo, motivo, respaldo } };
}

function contar(e: EntradaConteo): Valida {
  if (!/^\s*\d{1,6}\s*$/.test(texto(e.contadas))) return mal("contadas", "Escribe cuántas unidades contaste: un número entero, o 0 si no queda ninguna.");
  if (!/^\d{1,7}$/.test(texto(e.quedan))) return mal("articulo", "Recarga la página e intenta de nuevo.");
  const contadas = Number(e.contadas), quedan = Number(e.quedan);
  if (contadas === quedan) return mal("contadas", "El conteo coincide con el sistema: no hay nada que ajustar.");
  const valor = texto(e.valor).trim() ? centavos(e.valor) : undefined;
  if (valor === null || (quedan === 0 && valor === undefined)) return mal("valor", "Escribe cuánto valen en total, como 1500, 1500,50 o 1.234,00.");
  return { ok: true, datos: { contadas, quedan, ...(valor === undefined ? {} : { valor: valor / 100 }) } };
}

// Las unidades no cambian: viaja cuántas y cuánto valían, y el valor total correcto.
function corregirValor(e: EntradaConteo): Valida {
  if (!/^\d{1,7}$/.test(texto(e.quedan)) || !/^\d{1,11}(\.\d{1,2})?$/.test(texto(e.valen))) return mal("articulo", "Recarga la página e intenta de nuevo.");
  const quedan = Number(e.quedan), valen = Number(e.valen), valor = centavos(texto(e.valor));
  if (quedan === 0) return mal("articulo", "No queda ninguna unidad de ese artículo: no hay nada que valorar.");
  if (valor === null) return mal("valor", "Escribe cuánto valen en total: un importe mayor que cero, como 1500, 1500,50 o 1.234,00.");
  if (valor === aCentavos(valen)) return mal("valor", "Ese es el valor que ya tienen: no hay nada que ajustar.");
  return { ok: true, datos: { contadas: quedan, quedan, valen, valor: valor / 100 } };
}
