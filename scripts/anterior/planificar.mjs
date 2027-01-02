// Cruza lo vivo de la base anterior (vivo.json) con lo que ya está en el sistema y dice qué hay que escribir. No lee ni escribe nada.
export const GESTION = 2026;
const COBRA = { hoja_ruta: "hoja", radio_movil: "frecuencia_semanal", camioneta: "frecuencia_camioneta", volqueta: "frecuencia_volqueta" };

export const placa = (x) => String(x ?? "").toUpperCase().replace(/[^0-9A-Z]/g, "");
// Las notas entre paréntesis, los acentos y los espacios no cuentan.
export const palabras = (x) => String(x ?? "").toUpperCase().replace(/\(.*?\)/g, " ").normalize("NFD").replace(/[\u0300-\u036f]/g, "").split(/[^A-Z]+/).filter(Boolean);
const clave = (x) => palabras(x).join(" ");
// Dos escrituras de la misma persona: comparten dos palabras largas o más (un apellido repetido no alcanza).
export const parecido = (a, b) => palabras(a).filter((p) => p.length > 2 && palabras(b).includes(p)).length >= 2;

export function planificar(vivo, hay) {
  const dudas = [], duda = (que, dato, motivo) => dudas.push({ que, dato, motivo });
  const porPlaca = new Map(hay.vehiculos.filter((v) => v.placa_actual).map((v) => [placa(v.placa_actual), v]));
  const previa = new Map(hay.previas.filter((p) => p.gestion === GESTION).map((p) => [p.vehiculo_id, p]));
  const enBase = new Set(vivo.fichas.map((f) => f.placa).filter(Boolean));

  // Semanas de 2026: lo que dice la base. Un vehículo que ella no conoce se queda como está.
  const previas = [];
  for (const v of hay.vehiculos) {
    const p = placa(v.placa_actual), suyas = vivo.semanas[p];
    if (v.baja_fecha) { if (suyas) duda("semanas de 2026", p, "el vehículo está de baja aquí"); continue; }
    if (!suyas && !enBase.has(p)) { duda("semanas de 2026", p, "la base anterior no conoce esta placa: no se toca"); continue; }
    // Una volqueta que no pagó 2026 y tiene dos recibos anuales de 2027: nadie paga dos veces el mismo año, uno es el de 2026.
    const dosAnuales = v.modalidad === "volqueta" && (vivo.adelantadas[p]?.length ?? 0) > 1;
    const pagadas = suyas?.[COBRA[v.modalidad]] ?? (dosAnuales ? 52 : 0);
    if (suyas && !pagadas) { duda("semanas de 2026", p, `aquí es ${v.modalidad} y allá pagó como ${Object.keys(suyas).join(" y ")}: no se toca`); continue; }
    const hojas = Math.min(pagadas, 52), ya = previa.get(v.id);
    if (!ya || ya.exento || ya.hojas !== hojas) previas.push({ id: v.id, placa: p, hojas });
  }
  for (const p of Object.keys(vivo.semanas)) if (!porPlaca.has(p)) duda("semanas de 2026", p, "esa placa no está en el sistema");

  const adelantadas = [], anuales = []; // la volqueta paga el año de una vez, no por semana
  for (const [p, cobros] of Object.entries(vivo.adelantadas)) {
    const v = porPlaca.get(p);
    if (!v || v.baja_fecha) { duda("semanas de 2027", p, v ? "el vehículo está de baja aquí" : "esa placa no está en el sistema"); continue; }
    let desde = 1;
    for (const c of cobros) {
      if (c.cobra !== COBRA[v.modalidad]) { duda("semanas de 2027", p, `aquí es ${v.modalidad} y allá pagó como ${c.cobra}`); continue; }
      if (c.cobra === "frecuencia_volqueta") { if (!anuales.some((a) => a.id === v.id)) anuales.push({ id: v.id, placa: p, recibo: c.recibo, fecha: c.fecha }); continue; }
      const hasta = Math.min(52, desde + c.semanas - 1);
      adelantadas.push({ id: v.id, placa: p, semanas: Array.from({ length: hasta - desde + 1 }, (_, i) => desde + i), fecha: c.fecha, recibo: c.recibo });
      desde = hasta + 1;
    }
  }

  const porNombre = Map.groupBy(hay.personas, (p) => clave(p.nombre)), nuevas = new Map();
  // Quién debe o a quién se le debe: el titular de la placa si es la misma persona; si no, quien se llame igual; si no, se crea.
  function persona({ nombre, placa: p }) {
    const v = porPlaca.get(p);
    if (v?.titular_id && (clave(v.titular_nombre) === clave(nombre) || parecido(v.titular_nombre, nombre))) return { id: v.titular_id };
    const iguales = porNombre.get(clave(nombre)) ?? [];
    if (iguales.length === 1) return { id: iguales[0].id };
    if (iguales.length > 1) duda("persona", nombre, `hay ${iguales.length} con ese nombre: se usa la primera`);
    if (iguales.length) return { id: iguales[0].id };
    nuevas.set(clave(nombre), nombre);
    return { nueva: clave(nombre) };
  }
  const deudas = vivo.deudas.map((d) => ({ ...d, quien: persona(d), vehiculo: porPlaca.get(d.placa)?.id ?? null }));
  const prestamos = (vivo.prestamos ?? []).map((d) => ({ ...d, quien: persona(d) }));
  const ahorros = new Map();
  for (const a of vivo.ahorro) {
    const quien = persona(a), k = quien.id ?? quien.nueva, x = ahorros.get(k) ?? { quien, centavos: 0 };
    x.centavos += Math.round((a[GESTION] + a[GESTION + 1]) * 100);
    ahorros.set(k, x);
  }
  return { previas, adelantadas, anuales, deudas, prestamos, ahorros: [...ahorros.values()].filter((a) => a.centavos > 0), nuevas, dudas };
}
