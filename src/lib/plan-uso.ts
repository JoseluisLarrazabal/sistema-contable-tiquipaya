// «Plan de cuentas», parte 3: para qué se puede usar una cuenta de siete cifras según dónde se agrega, y lo que el formulario manda a la base.
// La base (agregar_cuenta_con_uso) vuelve a comprobarlo todo: esto solo decide qué se pregunta.
import { parsearMonto } from "./dinero.ts";
import { Invalida, texto, UUID } from "./socios-entrada.ts";

export type TipoUso = "caja" | "banco" | "ingreso" | "gasto" | "cobrar" | "pagar" | "activo";
export type Nota = { texto: string; href: string; enlace: string };

export const USOS_CUENTA: Record<TipoUso, string> = {
  caja: "Es una caja de efectivo", banco: "Es una cuenta de banco", ingreso: "Se cobra en «Otros ingresos»", gasto: "Se paga en «Egresos»",
  cobrar: "Se maneja como deuda por cobrar", pagar: "Se maneja como deuda por pagar", activo: "Es un bien que se deprecia",
};

// `uso`: lo que se puede contestar además de «Solo contabilidad». `nota`: lo que se hace en otra pantalla. Sin ninguno, no se pregunta.
export function usoDeCuenta(codigo: string, clase: string, naturaleza: string): { uso?: TipoUso; nota?: Nota } {
  if (!/^\d{7}$/.test(codigo)) return {};
  const en = (p: string) => codigo.startsWith(p);
  if (en("113")) return { nota: { texto: "El material, su precio y sus existencias van en su ficha.", href: "/materiales", enlace: "Ir a Materiales" } };
  if (en("12301") || codigo === "1230303") {
    return { nota: { texto: `${en("12301") ? "Un terreno" : "Una obra en curso"} no se deprecia: no lleva depreciación ni gasto. Su categoría va en la configuración de activos.`,
      href: "/configuracion/activos", enlace: "Categorías de activos" } };
  }
  if (en("124")) return { nota: { texto: "La depreciación acumulada se crea junto con su bien: agrega el bien dentro de 123 y el formulario la incluye.", href: "/configuracion/activos", enlace: "Categorías de activos" } };
  const deudora = naturaleza === "deudora";
  if (en("11101")) return clase === "activo" && deudora ? { uso: "caja" } : {};
  if (en("11103")) return clase === "activo" && deudora ? { uso: "banco" } : {};
  if (en("123")) return clase === "activo" && deudora ? { uso: "activo" } : {};
  if ((en("112") || en("122")) && clase === "activo") return deudora ? { uso: "cobrar" } : {};
  if (clase === "pasivo") return deudora ? {} : { uso: "pagar" };
  if (clase === "ingreso") return deudora ? {} : { uso: "ingreso" };
  if (clase === "gasto") return deudora ? { uso: "gasto" } : {};
  return {};
}

// Un fondo («f:CODIGO») o el reparto de otro concepto («r:[{fondo, importe}]»).
export type Destino = { fondo: string | null; reparto: { fondo: string; importe: number }[] | null };
export function leerDestino(v: string): Destino | null {
  if (v.startsWith("f:") && v.length > 2) return { fondo: v.slice(2), reparto: null };
  if (!v.startsWith("r:")) return null;
  try {
    const r = JSON.parse(v.slice(2)) as Destino["reparto"];
    return Array.isArray(r) && r.every((x) => typeof x?.fondo === "string" && typeof x.importe === "number") ? { fondo: null, reparto: r } : null;
  } catch {
    return null;
  }
}

const crudo = (f: FormData, k: string) => (typeof f.get(k) === "string" ? (f.get(k) as string).trim() : "");
function uno<T extends string>(f: FormData, k: string, opciones: readonly T[], falta: string): T {
  const v = crudo(f, k) as T;
  if (!opciones.includes(v)) throw new Invalida(falta, k);
  return v;
}

// El p_uso de la base, o null con «Solo contabilidad» (o sin pregunta).
export function leerUso(f: FormData): ({ tipo: string } & Record<string, unknown>) | null {
  const uso = crudo(f, "uso");
  if (!uso || uso === "no") return null;
  if (uso === "caja") {
    const usuarios = [...f.keys()].filter((k) => k.startsWith("u-") && UUID.test(k.slice(2)) && crudo(f, k))
      .map((k) => ({ id: k.slice(2), habitual: crudo(f, k) === "habitual" }));
    if (!usuarios.length) throw new Invalida("Elige quién usa la caja. Si todavía no la usa nadie, agrégala como «Solo contabilidad».");
    return { tipo: "caja", caja: uno(f, "caja_tipo", ["ingresos", "ahorro"], "Elige si la caja es general o de ahorro."), usuarios };
  }
  if (uso === "banco") {
    return { tipo: "banco", banco: texto(f, "banco", "Banco", 80, true), numero: texto(f, "numero", "Número de cuenta", 40, true),
      uso: uno(f, "banco_uso", ["general", "ahorro"], "Elige si la cuenta de banco es general o de ahorros.") };
  }
  if (uso === "cobrar" || uso === "pagar") return { tipo: "deuda", deuda: uso };
  if (uso === "gasto") {
    const v = crudo(f, "fondo_gasto");
    if (!v) throw new Invalida("Elige el fondo del gasto, o «Sin fondo fijo».", "fondo_gasto");
    return { tipo: "gasto", fondo: v === "-" ? null : v };
  }
  if (uso === "ingreso") {
    const cobro = uno(f, "cobro", ["precio", "libre"], "Elige si tiene precio fijo o importe libre.");
    const destino = leerDestino(crudo(f, "destino"));
    if (!destino || (cobro === "libre" && destino.reparto)) throw new Invalida("Elige a qué fondo va.", "destino");
    const roles = f.getAll("roles").map(String);
    if (!roles.length) throw new Invalida("Marca quién lo cobra.");
    const escrito = cobro === "precio" && !destino.reparto ? crudo(f, "precio") : "";
    const cent = escrito ? parsearMonto(escrito) : null;
    if (escrito && !cent) throw new Invalida("Precio: escribe un importe mayor que cero, con hasta 2 decimales (por ejemplo 90, 90,50 o 1.234,00).", "precio");
    // Con reparto, el precio es su suma; solo lo manda quien puede ponerlo (la pantalla lo marca).
    const suma = destino.reparto && crudo(f, "precio_reparto") === "si" ? destino.reparto.reduce((s, x) => s + Math.round(x.importe * 100), 0) : null;
    const precio = cent ?? suma;
    return { tipo: "ingreso", cobro, precio: precio === null ? null : precio / 100, fondo: destino.fondo, reparto: destino.reparto, roles };
  }
  if (uso === "activo") {
    if (f.get("auxiliar") === "si") throw new Invalida("Un bien que se deprecia no lleva subcuenta por persona: desmarca «Lleva subcuenta contable por persona».", "auxiliar");
    const nombre = texto(f, "nombre", "Nombre", 80, true)!;
    const siete = (k: string, que: string) => {
      const v = crudo(f, k);
      if (!/^\d{7}$/.test(v)) throw new Invalida(`${que}: escribe un código de siete cifras.`, k);
      return v;
    };
    const elegida = crudo(f, "gasto_cuenta");
    if (!elegida) throw new Invalida("Elige la cuenta del gasto de depreciación, o «Cuenta nueva».", "gasto_cuenta");
    const vida = crudo(f, "vida");
    if (vida && !/^\d{1,3}$/.test(vida)) throw new Invalida("Vida útil: escribe los años en cifras, o déjala vacía.", "vida");
    return {
      tipo: "activo",
      acumulada: { codigo: siete("ac_codigo", "Depreciación acumulada"), nombre: texto(f, "ac_nombre", "Nombre de la depreciación acumulada", 120) ?? `Depreciación acumulada de ${nombre}` },
      gasto: elegida === "nueva" ? { codigo: siete("gasto_codigo", "Gasto"), nombre: texto(f, "gasto_nombre", "Nombre del gasto", 120) ?? `Depreciación de ${nombre}` } : { codigo: elegida },
      vida: vida ? Number(vida) : null,
      fondo: crudo(f, "fondo_activo") || null,
    };
  }
  throw new Invalida("Di para qué se usa la cuenta.", "uso");
}

// Lo creado, para decirlo en pantalla. `r` es lo que devuelve la base.
export type Hecho = { tipo: TipoUso; moneda: string; caja?: string; unica?: boolean; conservan?: number; concepto?: string; ofrecido?: boolean; falta?: boolean; ahorro?: boolean; banco?: string };
export function lugaresDeUso(h: Hecho): { texto: string; enlaces: [href: string, texto: string][] } {
  const concepto: [string, string][] = h.concepto ? [[`/configuracion/conceptos/${encodeURIComponent(h.concepto)}`, "Su concepto, en Configuración"]] : [];
  switch (h.tipo) {
    case "caja": {
      const comunes: [string, string][] = [["/caja", "Cajas y arqueo"], ["/configuracion/cajas", "Quién la usa"], ["/configuracion/traspasos", "A qué banco pasa"]];
      const banco = " Falta elegir a qué banco pasa su dinero al cerrar el día: sin eso, se queda en la caja.";
      if (h.ahorro) return { texto: `Ya recibe el ahorro, con las hojas o por separado, y sale en el arqueo y en los reportes.${banco}`, enlaces: [["/cobrar", "Cobrar"], ["/ahorros", "Ahorros"], ...comunes] };
      return h.moneda === "USD"
        ? { texto: `Ya sale al cobrar en dólares en «Otros ingresos», en las deudas en dólares, en el arqueo y en los traspasos.${banco}`, enlaces: [["/ingresos", "Otros ingresos"], ...comunes, ["/caja/traspasos", "Traspasos"]] }
        : { texto: `Ya sale al cobrar (hojas, frecuencias y otros ingresos), en el arqueo, en el cierre y en los traspasos.${banco}`, enlaces: [["/cobrar", "Cobrar"], ["/ingresos", "Otros ingresos"], ...comunes, ["/caja/traspasos", "Traspasos"]] };
    }
    case "banco": return { texto: "Ya sale en los traspasos, en la conciliación y, si es general, al pagar un egreso.",
      enlaces: [["/caja/traspasos", "Traspasos"], ["/contabilidad/conciliacion-banco", "Conciliación"], ["/egresos", "Egresos"]] };
    case "ingreso": return h.ofrecido
      ? { texto: "Ya sale en «Otros ingresos» para quien marcaste.", enlaces: [["/ingresos", "Otros ingresos"], ...concepto] }
      : { texto: "Todavía NO se ofrece para cobrar: falta el precio, que lo pone Contabilidad.", enlaces: concepto };
    case "gasto": return { texto: "Ya sale en «Egresos».", enlaces: [["/egresos", "Egresos"], ...concepto] };
    case "cobrar":
    case "pagar": return { texto: `Sus saldos se manejan como deudas por ${h.tipo}.`, enlaces: [["/cuentas", "Cuentas por cobrar y por pagar"], ["/configuracion/deudas", "Configuración de deudas"]] };
    case "activo": return { texto: h.falta ? "Categoría creada. Falta completar su vida útil o su fondo antes de depreciar." : "Categoría creada y completa.",
      enlaces: [["/contabilidad/activos/nuevo", "Registrar un bien"], ["/configuracion/activos", "La categoría"]] };
  }
}
