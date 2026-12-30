// Validación de la entrada de cobrarHojas en la frontera del Server Action: lo que llega del navegador no es de fiar.

export function esFechaReal(s: unknown): s is string {
  const m = typeof s === "string" ? /^(\d{4})-(\d{2})-(\d{2})$/.exec(s) : null;
  if (!m) return false;
  const [y, mes, d] = [Number(m[1]), Number(m[2]), Number(m[3])];
  const f = new Date(Date.UTC(y, mes - 1, d));
  return f.getUTCFullYear() === y && f.getUTCMonth() === mes - 1 && f.getUTCDate() === d;
}

export function entradaCobroValida(lunes: unknown, ahorro: unknown, totalEsperado: unknown, maximo = 53): boolean {
  return (
    Array.isArray(lunes) && lunes.length >= 1 && lunes.length <= maximo && lunes.every(esFechaReal) &&
    (ahorro === null || (typeof ahorro === "number" && Number.isFinite(ahorro))) &&
    typeof totalEsperado === "number" && Number.isFinite(totalEsperado)
  );
}

// Qué se envía a cobrar, según lo que corresponde al vehículo. El total va en Bs (lo que el cajero vio) y el servidor lo confirma o rechaza.
// precio: en Bs, por hoja, semana o gestión, solo si se escribió otro que la tarifa; vale para todo el cobro menos el ahorro.
// caja y cajaAhorro: el código de la caja donde entra; sin ellos la base usa la habitual de quien cobra.
export type EnvioCobro = { precio?: number; caja?: string; cajaAhorro?: string } & (
  // atraso: las primeras n semanas de lunes ya pasaron (sin hoja, a otra tarifa en centavos). La base recibe n y rechaza si ya no coincide.
  // ahorro: el de la semana actual (y las adelantadas); ahorroNivelado: el de las atrasadas, que se registra aparte.
  | { modo: "hoja"; lunes: string[]; ahorro: number | null; ahorroNivelado?: number; total: number; atraso?: { n: number; precio: number } }
  // derecho: las semanas son de derecho al trabajo (mismo orden y mismos precios por gestión; otra función de la base).
  | { modo: "frecuencia_semanal"; lunes: string[]; total: number; derecho?: boolean }
  | { modo: "frecuencia_anual"; gestion: number; total: number } // volqueta: un pago por gestión
  | { modo: "nivelacion"; gestion: number; total: number; cantidad?: number; unidad?: "hojas" | "semanas" }); // cantidad y unidad: solo para mostrar el panel; la base no los recibe

const gestionValida = (g: unknown) => typeof g === "number" && Number.isInteger(g) && g >= 2000 && g <= 2200;
const totalValido = (t: unknown) => typeof t === "number" && Number.isFinite(t) && t > 0;
const atrasoValido = (a: unknown) => {
  if (a === undefined) return true;
  const n = (a as { n?: unknown } | null)?.n;
  return typeof n === "number" && Number.isInteger(n) && n >= 0 && n <= 53;
};

export function envioCobroValido(e: unknown): e is EnvioCobro {
  if (typeof e !== "object" || e === null) return false;
  const x = e as Record<string, unknown>;
  if (!totalValido(x.total) || (x.precio !== undefined && !totalValido(x.precio))) return false;
  if (![x.caja, x.cajaAhorro].every((c) => c === undefined || (typeof c === "string" && c.length <= 40))) return false;
  switch (x.modo) {
    case "hoja": return entradaCobroValida(x.lunes, x.ahorro ?? null, x.total) && atrasoValido(x.atraso) && (x.ahorroNivelado === undefined || totalValido(x.ahorroNivelado));
    case "frecuencia_semanal": return entradaCobroValida(x.lunes, null, x.total, 530); // quien debe varias gestiones las paga juntas
    case "frecuencia_anual":
    case "nivelacion": return gestionValida(x.gestion);
    default: return false;
  }
}

// La función de la base que cobra cada modo y sus argumentos.
export function llamadaDeCobro(clave: string, vehiculo: string, e: EnvioCobro): [string, Record<string, unknown>] {
  const base = { p_clave: clave, p_vehiculo: vehiculo, p_total_esperado: e.total, ...(e.precio !== undefined && { p_precio: e.precio }), ...(e.caja && { p_caja: e.caja }) };
  switch (e.modo) {
    case "hoja": return ["cobrar_hojas", { ...base, p_lunes: e.lunes, p_ahorro: e.ahorro, p_atrasadas: e.atraso?.n ?? 0, ...(e.ahorroNivelado && { p_ahorro_nivelado: e.ahorroNivelado }), ...(e.cajaAhorro && { p_caja_ahorro: e.cajaAhorro }) }];
    case "frecuencia_semanal": return [e.derecho ? "cobrar_derecho" : "cobrar_frecuencias", { ...base, p_lunes: e.lunes }];
    case "frecuencia_anual": return ["cobrar_frecuencia_anual", { ...base, p_gestion: e.gestion }];
    case "nivelacion": return ["nivelar_hojas", { ...base, p_gestion: e.gestion }];
  }
}
