// Cruza lo vivo de la base anterior (vivo.json) con lo que ya está en el sistema y dice qué hay que escribir. No lee ni escribe nada.
export const GESTION = 2026, MOTIVO = "Base del sistema anterior al 31/12/2026";
const COBRA = { hoja_ruta: "hoja", radio_movil: "frecuencia_semanal", camioneta: "frecuencia_camioneta", volqueta: "frecuencia_volqueta" };

export const placa = (x) => String(x ?? "").toUpperCase().replace(/[^0-9A-Z]/g, "");
// Las notas entre paréntesis, los acentos y los espacios no cuentan.
export const palabras = (x) => String(x ?? "").toUpperCase().replace(/\(.*?\)/g, " ").normalize("NFD").replace(/[\u0300-\u036f]/g, "").split(/[^A-Z]+/).filter(Boolean);
const clave = (x) => palabras(x).join(" ");
const unaLetra = (a, b) => { // se escriben igual salvo una letra cambiada, de más o de menos
  const [x, y] = a.length <= b.length ? [a, b] : [b, a];
  let i = 0;
  while (i < x.length && x[i] === y[i]) i++;
  return x.slice(x.length === y.length ? i + 1 : i) === y.slice(i + 1);
};
// Dos escrituras de la misma persona: todas las palabras largas de un nombre (dos o más) están en el otro, con una letra de margen si son de seis o más.
// Compartir los dos apellidos no alcanza: eso es un hermano.
export const parecido = (a, b) => {
  const [x, y] = [a, b].map((n) => palabras(n).filter((p) => p.length > 2)).sort((m, n) => m.length - n.length);
  return x.length >= 2 && x.every((p) => y.some((q) => p === q || (p.length > 5 && q.length > 5 && unaLetra(p, q))));
};

export function planificar(vivo, hay) {
  // «motivo» sale contado en la consola: sin nombres ni importes. Lo propio de cada caso va en «nota», solo al archivo.
  const dudas = [], duda = (que, dato, motivo, nota = "") => dudas.push({ que, dato, motivo, nota });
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
    const dosAnuales = v.modalidad === "volqueta" && !suyas && (vivo.adelantadas[p] ?? []).filter((c) => c.cobra === "frecuencia_volqueta").length > 1;
    const pagadas = suyas?.[COBRA[v.modalidad]] ?? (dosAnuales ? 52 : 0);
    if (suyas && !pagadas) { duda("semanas de 2026", p, `aquí es ${v.modalidad} y allá pagó como ${Object.keys(suyas).join(" y ")}: no se toca`); continue; }
    if (suyas && Object.keys(suyas).length > 1) duda("semanas de 2026", p, "pagó con dos modalidades: se carga solo la de hoy", `pagó ${Object.entries(suyas).map(([k, n]) => `${n} como ${k}`).join(" y ")}; se cargan ${Math.min(pagadas, 52)}`);
    const hojas = Math.min(pagadas, 52), ya = previa.get(v.id);
    if (ya && !ya.exento && ya.hojas !== hojas && ya.motivo !== MOTIVO) { duda("semanas de 2026", p, "se anotó otra cantidad a mano: queda lo de aquí", `aquí ${ya.hojas}, la base dice ${hojas}`); continue; }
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
  const homonimos = new Set();
  // Quién debe o a quién se le debe: el titular de la placa si se llama igual; si no, el único con ese nombre; si no, el titular escrito parecido; si no, se crea.
  function persona({ nombre, placa: p }) {
    const v = porPlaca.get(p);
    if (v?.titular_id && clave(v.titular_nombre) === clave(nombre)) return { id: v.titular_id };
    const iguales = porNombre.get(clave(nombre)) ?? [];
    if (iguales.length === 1) return { id: iguales[0].id };
    if (iguales.length > 1) { // no se adivina a quién cargarle dinero: la carga se detiene
      homonimos.add(nombre);
      duda("persona", nombre, "hay más de una con ese nombre y ninguna es titular de la placa", `${iguales.length} personas, placa ${p ?? "sin placa"}`);
      return {};
    }
    if (v?.titular_id && parecido(v.titular_nombre, nombre)) {
      duda("persona", nombre, "se carga al titular de la placa, escrito aquí con una diferencia", v.titular_nombre);
      return { id: v.titular_id };
    }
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
  for (const a of vivo.a_favor ?? []) duda("pago de más", a.nombre, "pagó más que su deuda: no se carga", `Bs ${a.sobra.toFixed(2)}, recibo ${a.recibo}`);
  for (const s of vivo.fichas_sin_placa ?? []) duda("semanas de 2026", s.nombre, "semanas pagadas en una ficha sin placa: no se cargan", `${s.semanas} semanas`);
  return { homonimos, previas, adelantadas, anuales, deudas, prestamos, ahorros: [...ahorros.values()].filter((a) => a.centavos > 0), nuevas, dudas };
}
