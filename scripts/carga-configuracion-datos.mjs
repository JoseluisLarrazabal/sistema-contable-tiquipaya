// Lo puro de la carga de configuración: leer los CSV, validarlos y comparar con lo que ya hay en la base. No toca la red ni el disco.
// Las reglas del negocio las decide la base; aquí solo se atrapa antes de escribir lo que dejaría la carga a medias.
import { COBRADORES, llevaRequisito, NATURALEZAS, REQUISITOS, USOS } from "../src/lib/conceptos.ts";
import { leerCsv } from "../src/lib/csv.ts";
import { parsearMonto } from "../src/lib/dinero.ts";
import { fechaReal, hoyIso } from "../src/lib/fechas.ts";
import { cuentasDeDiferencia, lineasDeDeuda, lineasDeTraspaso } from "../src/lib/obligaciones-entrada.ts";
import { leerPlan } from "../src/lib/plan-csv.ts";

const COLUMNAS = {
  conceptos: ["codigo", "nombre", "tipo", "serie", "quien_cobra", "cuenta", "fondo", "precio", "desde", "uso", "requisito", "pide_persona", "precio_estable", "estado", "falta", "nota"],
  articulos: ["codigo", "nombre", "precio", "fondo", "cuenta_inventario", "cuenta_venta", "cuenta_costo", "estado", "falta"],
  catalogos: ["tipo", "codigo", "nombre", "valor", "cuenta", "moneda", "banco", "numero_cuenta", "pasa_a", "desde", "estado", "falta", "nota"],
};
const TIPOS = ["gestion", "plan", "fondo", "serie", "banco", "caja", "linea", "feriado", "cuenta_deuda"];
const CODIGO = /^[A-Za-z0-9_-]{1,20}$/;

const aFecha = (s) => {
  const m = /^(\d{1,2})\/(\d{1,2})\/(\d{4})$/.exec(s); // Excel en español reescribe las fechas así al guardar
  const iso = m ? `${m[3]}-${m[2].padStart(2, "0")}-${m[1].padStart(2, "0")}` : s;
  return fechaReal(iso) ? iso : null;
};
const siNo = (s) => (["si", "sí"].includes(s.toLowerCase()) ? true : s.toLowerCase() === "no" ? false : null);
const porEtiqueta = (tabla, texto) => Object.keys(tabla).find((k) => tabla[k].etiqueta.toLowerCase() === texto.toLowerCase());

function filasDe(archivo, texto, mal) {
  if (texto.includes("\uFFFD")) { mal(archivo, 1, "no está en UTF-8: guárdalo como «CSV UTF-8»."); return []; }
  let reg;
  try { reg = leerCsv(texto); } catch (e) { mal(archivo, e.fila ?? 1, e.message); return []; }
  const cab = (reg[0] ?? []).map((c) => c.trim().toLowerCase());
  const faltan = COLUMNAS[archivo].filter((c) => !cab.includes(c));
  if (faltan.length) { mal(archivo, 1, `faltan las columnas: ${faltan.join(", ")}.`); return []; }
  const filas = [];
  reg.slice(1).forEach((celdas, i) => {
    if (celdas.every((c) => c.trim() === "")) return;
    if (celdas.slice(cab.length).some((c) => c.trim() !== "")) return mal(archivo, i + 2, "tiene más columnas que el encabezado.");
    filas.push({ n: i + 2, ...Object.fromEntries(cab.map((c, k) => [c, (celdas[k] ?? "").trim()])) });
  });
  return filas;
}

// textos: { conceptos, catalogos, plan, articulos? }. Devuelve lo que está «listo», lo «por validar», lo que «no se carga», los errores y los avisos.
export function leerConfiguracion(textos, hoy = hoyIso()) {
  const errores = [], avisos = [], porValidar = [], noSeCarga = [];
  const mal = (archivo, n, m) => errores.push(`${archivo}.csv, fila ${n}: ${m}`);

  let lectura = { filas: [], errores: [], total: 0 };
  try { lectura = leerPlan(textos.plan); } catch (e) { errores.push(`plan de cuentas: ${e.message}`); }
  errores.push(...lectura.errores.map((e) => `plan de cuentas, ${e}`));
  const plan = new Map(lectura.filas.map((c) => [c.codigo, c]));

  const listos = Object.fromEntries([...TIPOS, "concepto", "articulo"].map((t) => [t, []]));
  const vistos = new Set();
  const clasificar = (archivo, f, clave) => {
    const estado = f.estado.toLowerCase();
    if (clave) {
      const k = clave.toLowerCase();
      if (vistos.has(k)) mal(archivo, f.n, `código repetido: ${f.codigo || f.desde}.`);
      vistos.add(k);
    }
    if (estado === "por validar" || estado === "no se carga") {
      if (!f.falta) mal(archivo, f.n, `está «${estado}» y la columna «falta» no dice ${estado === "por validar" ? "qué falta" : "por qué"}.`);
      (estado === "por validar" ? porValidar : noSeCarga).push({ archivo, tipo: f.tipo, codigo: f.codigo, nombre: f.nombre, falta: f.falta });
      return false;
    }
    if (estado !== "listo") { mal(archivo, f.n, `estado desconocido «${f.estado}»: usa «listo», «por validar» o «no se carga».`); return false; }
    return true;
  };

  // Catálogo por catálogo: las cuentas de una caja o un banco.
  const cuentaUsable = (archivo, f, codigo) => {
    const c = plan.get(codigo);
    if (!c) mal(archivo, f.n, `la cuenta ${codigo || "(vacía)"} no existe en el plan.`);
    else if (!c.imputable) mal(archivo, f.n, `la cuenta ${codigo} no es imputable (es de agrupación).`);
    else if (c.activa === false) mal(archivo, f.n, `la cuenta ${codigo} está inactiva en el plan.`);
    else return c;
    return null;
  };

  const catalogos = filasDe("catalogos", textos.catalogos, mal);
  const bancosListos = new Set(catalogos.filter((f) => f.tipo === "banco" && f.estado.toLowerCase() === "listo").map((f) => f.codigo));
  const cuentasDeCaja = new Set();
  for (const f of catalogos) {
    const t = f.tipo;
    if (!TIPOS.includes(t)) { mal("catalogos", f.n, `tipo desconocido «${t}»: ${TIPOS.join(", ")}.`); continue; }
    const id = f.codigo || (t === "feriado" ? aFecha(f.desde) ?? f.desde : "");
    if (!clasificar("catalogos", f, id && `${t === "banco" ? "caja" : t}:${id}`)) continue;
    const x = { ...f };
    if (t !== "feriado" && !CODIGO.test(f.codigo) && !(t === "cuenta_deuda" && /^\d+$/.test(f.codigo))) mal("catalogos", f.n, `código inválido «${f.codigo}».`);
    if (!["serie", "cuenta_deuda"].includes(t) && !f.nombre && t !== "gestion") mal("catalogos", f.n, "falta el nombre.");
    if (["gestion", "plan", "fondo", "feriado"].includes(t)) {
      x.desde = aFecha(f.desde);
      if (!x.desde) mal("catalogos", f.n, `fecha mal escrita «${f.desde}»: AAAA-MM-DD o DD/MM/AAAA.`);
    }
    if (t === "serie") {
      if (!/^[A-Z]{2,6}$/.test(f.codigo)) mal("catalogos", f.n, "el código de una serie son de 2 a 6 letras mayúsculas.");
      if (!/^\d{1,9}$/.test(f.valor)) mal("catalogos", f.n, `último número mal escrito «${f.valor}».`);
      x.valor = Number(f.valor);
      if (!f.nombre) mal("catalogos", f.n, "falta el nombre.");
    }
    if (t === "caja" && !["ingresos", "ahorro"].includes(f.valor)) mal("catalogos", f.n, "en una caja, valor es «ingresos» o «ahorro».");
    if (t === "banco" && !["general", "ahorro"].includes(f.valor)) mal("catalogos", f.n, "en un banco, valor es «general» o «ahorro».");
    if (t === "caja" || t === "banco") {
      if (!["BOB", "USD"].includes(f.moneda)) mal("catalogos", f.n, "moneda: BOB o USD.");
      if (t === "banco" && (!f.banco || !f.numero_cuenta)) mal("catalogos", f.n, "faltan el banco o el número de cuenta.");
      if (/^\d+([.,]\d+)?e\+\d+$/i.test(f.numero_cuenta)) mal("catalogos", f.n, "Excel convirtió el número de cuenta en notación científica: escríbelo como texto.");
      const c = cuentaUsable("catalogos", f, f.cuenta);
      if (c && (c.clase !== "activo" || c.requiere_auxiliar || (c.moneda ?? "BOB") !== f.moneda)) mal("catalogos", f.n, `la cuenta ${f.cuenta} no sirve de caja o banco (activo, sin persona y en ${f.moneda}).`);
      if (cuentasDeCaja.has(f.cuenta)) mal("catalogos", f.n, `la cuenta ${f.cuenta} ya es de otra caja o banco.`);
      cuentasDeCaja.add(f.cuenta);
    }
    if (t === "caja") {
      const banco = f.pasa_a && catalogos.find((b) => b.tipo === "banco" && b.codigo === f.pasa_a);
      if (banco && banco.moneda !== f.moneda) mal("catalogos", f.n, `«pasa_a»: el banco ${f.pasa_a} es en ${banco.moneda} y la caja en ${f.moneda}.`);
      if (banco && (banco.valor === "ahorro") !== (f.valor === "ahorro")) mal("catalogos", f.n, `«pasa_a»: las cajas de ahorro pasan al banco de ahorros y las de ingresos al general; ${f.pasa_a} no corresponde.`);
    }
    if (t === "caja" && f.pasa_a) {
      if (!catalogos.some((b) => b.tipo === "banco" && b.codigo === f.pasa_a)) mal("catalogos", f.n, `«pasa_a» nombra un banco que no está en la lista: ${f.pasa_a}.`);
      else if (!bancosListos.has(f.pasa_a)) { avisos.push(`La caja ${f.codigo} queda sin banco de destino: ${f.pasa_a} está por validar.`); x.pasa_a = ""; }
    }
    if (t === "cuenta_deuda") {
      if (!["cobrar", "pagar", "rendir"].includes(f.valor)) mal("catalogos", f.n, "en una cuenta de deudas, valor es «cobrar», «pagar» o «rendir».");
      cuentaUsable("catalogos", f, f.codigo);
    }
    listos[t].push(x);
  }

  for (const d of listos.cuenta_deuda) {
    if (cuentasDeCaja.has(d.codigo)) mal("catalogos", d.n, `la cuenta ${d.codigo} es de una caja o banco: no puede llevar deudas.`);
  }

  const fondos = new Set(listos.fondo.map((f) => f.codigo));
  const series = new Set(listos.serie.map((f) => f.codigo));
  const deDeuda = new Set(listos.cuenta_deuda.map((f) => f.codigo));
  const usos = new Set();
  for (const f of filasDe("conceptos", textos.conceptos, mal)) {
    if (!clasificar("conceptos", f, `concepto:${f.codigo}`)) continue;
    const m = (t) => mal("conceptos", f.n, `${f.codigo}: ${t}`);
    const x = { n: f.n, codigo: f.codigo, nombre: f.nombre, serie: f.serie, cuenta: f.cuenta, uso: f.uso || null, requisito: f.requisito || null, reparto: null };
    if (!CODIGO.test(f.codigo)) m("código inválido (hasta 20 letras, números, guion).");
    if (!f.nombre || f.nombre.length > 80) m("el nombre falta o pasa de 80 letras.");
    x.naturaleza = porEtiqueta(NATURALEZAS, f.tipo);
    if (!x.naturaleza || (!NATURALEZAS[x.naturaleza].simple && x.naturaleza !== "traspaso")) m(`tipo «${f.tipo}» desconocido o que este programa no carga.`);
    if (!series.has(f.serie)) m(`la serie ${f.serie || "(vacía)"} no está entre las series listas.`);
    const quien = porEtiqueta(COBRADORES, f.quien_cobra);
    if (!quien) m(`quién cobra «${f.quien_cobra}»: ${Object.values(COBRADORES).map((c) => c.etiqueta).join(", ")}.`);
    x.roles = quien ? [...COBRADORES[quien].roles] : [];
    x.libre = f.precio.toLowerCase() === "libre";
    x.centavos = x.libre ? null : parsearMonto(f.precio);
    if (!x.libre && !(x.centavos > 0)) m(`importe mal escrito «${f.precio}»: un número con hasta 2 decimales, o «libre».`);
    x.desde = aFecha(f.desde);
    if (!x.desde) m(`fecha mal escrita «${f.desde}».`);
    x.persona = siNo(f.pide_persona);
    x.estable = siNo(f.precio_estable);
    if (x.persona === null || x.estable === null) m("pide_persona y precio_estable son «si» o «no».");
    if (x.naturaleza === "egreso" && (!x.libre || f.serie !== "EG")) m("un egreso es de importe libre y de la serie EG.");
    if (quien === "ventanilla" && ((x.libre && f.codigo !== "10016") || !["ingreso_libre", "ingreso_restringido"].includes(x.naturaleza))) m("la ventanilla solo cobra ingresos con precio fijo (y el 10016, reposición de material).");

    x.especial = x.naturaleza === "traspaso" ? "traspaso" : x.uso?.startsWith("deuda_") ? "deuda" : null;
    if (x.especial) {
      // La columna «cuenta» trae la diferencia de cambio: «ganancia + pérdida».
      x.cuentas = f.cuenta.split("+").map((c) => c.trim());
      const clases = ["ingreso", "gasto"];
      if (x.cuentas.length !== 2) m("cuenta: la de ganancia y la de pérdida, «4210201 + 6310201».");
      x.cuentas.forEach((codigo, k) => {
        const c = cuentaUsable("conceptos", f, codigo);
        if (c && (c.requiere_auxiliar || (c.moneda ?? "BOB") !== "BOB" || c.clase !== clases[k])) {
          m(`la cuenta ${codigo} no sirve de diferencia de cambio (${clases[k] ?? "sobra"}, en Bs y sin persona).`);
        }
      });
      if (!x.libre || f.fondo.toLowerCase() !== "sin fondo") m("un traspaso o una deuda es de importe libre y va «sin fondo».");
      x.fondo = null;
    } else {
      const cta = cuentaUsable("conceptos", f, f.cuenta);
      x.ctaPersona = cta?.requiere_auxiliar === true;
      if (x.ctaPersona && !x.persona) m(`la cuenta ${f.cuenta} exige persona: pide_persona tiene que ser «si».`);
      if (cta && (cta.moneda ?? "BOB") !== "BOB" && !x.libre) m(`la cuenta ${f.cuenta} está en dólares y el precio es en Bs.`);
      if (cuentasDeCaja.has(f.cuenta)) m(`la cuenta ${f.cuenta} es de una caja o banco.`);
      if (deDeuda.has(f.cuenta)) m(`la cuenta ${f.cuenta} lleva deudas por persona: se registra en Cuentas por cobrar y por pagar, no como concepto.`);

      // fondo: un código, «al registrar» (lo elige quien registra), «sin fondo» o un reparto «F1=57 + F2=33» que suma el precio.
      x.fondo = null;
      x.conFondo = f.fondo.toLowerCase() !== "sin fondo";
      if (f.fondo.includes("=")) {
        const partes = f.fondo.split("+").map((p) => p.split("=").map((s) => s.trim()));
        x.reparto = partes.map(([fondo, importe]) => ({ fondo, importe: (parsearMonto(importe ?? "") ?? NaN) / 100 }));
        for (const p of x.reparto) if (!fondos.has(p.fondo) || !(p.importe > 0)) m(`reparto: el fondo ${p.fondo} no está entre los listos o su importe está mal escrito.`);
        if (x.reparto.length < 2 || new Set(x.reparto.map((p) => p.fondo)).size !== x.reparto.length) m("reparto: al menos dos fondos, sin repetir.");
        if (x.naturaleza === "egreso" || x.libre) m("el reparto solo vale en un cobro con precio fijo.");
        const suma = x.reparto.reduce((t, p) => t + Math.round(p.importe * 100), 0);
        if (!x.libre && suma !== x.centavos) m(`el reparto suma Bs ${suma / 100} y el precio es Bs ${x.centavos / 100}.`);
      } else if (!["al registrar", "sin fondo"].includes(f.fondo.toLowerCase())) {
        if (!fondos.has(f.fondo)) m(`el fondo ${f.fondo || "(vacío)"} no está entre los listos.`);
        x.fondo = f.fondo;
      } else if (f.fondo.toLowerCase() === "al registrar" && !x.libre) {
        m("«al registrar» solo vale con importe libre: un precio fijo lleva su fondo o su reparto.");
      }

    }

    if (x.uso) {
      const u = USOS[x.uso];
      if (!u || !u.aplica({ naturaleza: x.naturaleza, importe_libre: x.libre })) m(`el uso «${x.uso}» no existe o pide ${u?.requisito}.`);
      if (u?.serie && u.serie !== f.serie) m(`el uso «${x.uso}» va con la serie ${u.serie}.`);
      if (usos.has(x.uso)) m(`otro concepto ya tiene el uso «${x.uso}».`);
      usos.add(x.uso);
    }
    if (x.requisito && (!Object.hasOwn(REQUISITOS, x.requisito) || !llevaRequisito(x))) {
      m(`requisito «${x.requisito}»: ${Object.keys(REQUISITOS).join(", ")}, y solo en un ingreso sin uso.`);
    }
    listos.concepto.push(x);
  }

  // Artículos: cada fila es un concepto de material con su precio, sus cuentas y su existencia en cero (crear_articulo).
  for (const f of textos.articulos ? filasDe("articulos", textos.articulos, mal) : []) {
    if (!clasificar("articulos", f, `concepto:${f.codigo}`)) continue; // un artículo es un concepto: el código no se puede repetir
    const m = (t) => mal("articulos", f.n, `${f.codigo}: ${t}`);
    if (!CODIGO.test(f.codigo)) m("código inválido (hasta 20 letras, números, guion; sin espacios).");
    if (!f.nombre || f.nombre.length > 80) m("el nombre falta o pasa de 80 letras.");
    const centavos = parsearMonto(f.precio);
    if (!(centavos >= 10)) m(`precio mal escrito «${f.precio}»: desde Bs 0,10.`);
    if (!fondos.has(f.fondo)) m(`el fondo ${f.fondo || "(vacío)"} no está entre los listos.`);
    for (const [columna, clase] of [["cuenta_inventario", "activo"], ["cuenta_venta", "ingreso"], ["cuenta_costo", "gasto"]]) {
      const c = cuentaUsable("articulos", f, f[columna]);
      if (c && (c.clase !== clase || c.requiere_auxiliar || (c.moneda ?? "BOB") !== "BOB")) m(`la cuenta ${f[columna]} no sirve de ${columna.replace("_", " de ")} (${clase}, en Bs y sin persona).`);
    }
    if (cuentasDeCaja.has(f.cuenta_inventario) || deDeuda.has(f.cuenta_inventario)) m(`la cuenta ${f.cuenta_inventario} es de una caja o de deudas: el inventario necesita la suya.`);
    listos.articulo.push({ ...f, centavos });
  }

  if (listos.plan.length !== 1) errores.push("catalogos.csv: tiene que haber exactamente una fila «plan» lista.");
  // Lo que la base rechazaría a mitad de carga: el plan y las gestiones empiezan un día 1, y ninguna regla antes que el plan.
  for (const f of [...listos.plan, ...listos.gestion]) if (f.desde && !f.desde.endsWith("-01")) errores.push(`catalogos.csv, fila ${f.n}: ${f.tipo} empieza el día 1 de un mes.`);
  const rige = listos.plan[0]?.desde;
  for (const c of listos.concepto) if (rige && c.desde && c.desde < rige) errores.push(`conceptos.csv, fila ${c.n}: ${c.codigo}: empieza antes que el plan de cuentas (${rige}).`);
  // Con esto y lo de arriba, el fondo tampoco empieza después que ningún concepto que lo usa.
  for (const f of listos.fondo) if (rige && f.desde > rige) errores.push(`catalogos.csv, fila ${f.n}: el fondo ${f.codigo} empieza después que el plan de cuentas (${rige}).`);
  for (const anio of ["2026", "2027"]) {
    const g = listos.gestion.find((x) => x.codigo === anio);
    if (!g) errores.push(`catalogos.csv: falta la gestión ${anio}, lista.`);
    else if (g.desde !== `${anio}-01-01`) errores.push(`catalogos.csv, fila ${g.n}: la gestión ${anio} empieza el 1 de enero de ${anio}.`);
  }
  listos.gestion.sort((a, b) => a.codigo.localeCompare(b.codigo));

  // Los usos sin los que Configuración queda incompleta.
  for (const u of ["hoja", "ahorro", "nivelacion", "frecuencia_semanal", "frecuencia_anual"]) {
    if (!usos.has(u)) avisos.push(`Ningún concepto listo tiene el uso «${u}», que Configuración pide.`);
  }
  for (const f of [...listos.plan, ...listos.fondo, ...listos.concepto]) {
    if (f.desde > hoy) avisos.push(`${f.codigo} rige desde el ${f.desde}, después de hoy: hasta entonces no se puede usar.`);
  }
  for (const b of listos.banco) {
    const largo = b.numero_cuenta.replace(/\D/g, "").length > 15;
    avisos.push(`Cotejar con el extracto: ${b.codigo} «${b.nombre}», ${b.banco}, cuenta ${b.numero_cuenta}.${largo ? " Tiene más de 15 dígitos y Excel los redondea: revisar uno por uno." : ""}`);
  }
  return { errores, avisos, porValidar, noSeCarga, listos, cuentas: lectura.filas };
}

const orden = (v) => JSON.stringify(Array.isArray(v) ? v.map(orden).sort() : v && typeof v === "object" ? Object.fromEntries(Object.entries(v).sort()) : v ?? null);
const difiere = (hay, quiere) => Object.keys(quiere).filter((k) => orden(hay[k]) !== orden(quiere[k]));

const cuentaNormal = (c) => ({
  nombre: c.nombre, naturaleza: c.naturaleza, clase: c.clase, imputable: c.imputable, requiere_auxiliar: c.requiere_auxiliar ?? false,
  moneda: c.moneda ?? "BOB", rubro_eeff: c.rubro_eeff || null, activa: c.activa ?? true,
});

// Con un plan ya activo, la base solo deja cambiarlo a quien pasó por su contraseña (20270208350000): hay que pedir el permiso antes de escribir.
const CAMBIAN_EL_PLAN = new Set(["crear_plan", "importar_plan_cuentas", "activar_plan", "cambiar_estado_cuenta"]);
export const pidePermisoDelPlan = (pasos, planes) => planes.some((p) => p.vigente_desde)
  && pasos.some((p) => p.accion === "crear" && p.llamadas.some((l) => CAMBIAN_EL_PLAN.has(l.rpc)));

// base: lo que hay hoy (vistas v_*). Devuelve los pasos en el orden de carga, cada uno «crear», «igual» o «distinto».
// Un paso a crear trae sus llamadas [{rpc, args}]; args puede ser una función del contexto (el id del plan recién creado).
// «aviso» no detiene ni escribe: es algo que se cambió en pantalla sobre un plan ya activo.
export function planificar({ listos, cuentas }, base) {
  const pasos = [];
  const usadas = [...listos.caja.map((x) => x.cuenta), ...listos.banco.map((x) => x.cuenta), ...listos.cuenta_deuda.map((x) => x.codigo),
    ...listos.concepto.flatMap((x) => x.cuentas ?? [x.cuenta]), ...listos.articulo.flatMap((x) => [x.cuenta_inventario, x.cuenta_venta, x.cuenta_costo])];
  const paso = (que, hay, quiere, llamadas) => {
    if (!hay) return pasos.push({ que, accion: "crear", llamadas });
    const d = difiere(hay, quiere);
    pasos.push(d.length ? { que, accion: "distinto", motivo: `ya existe con otro valor en: ${d.join(", ")}` } : { que, accion: "igual" });
  };
  const llama = (rpc, args) => ({ rpc, args });

  for (const g of listos.gestion) {
    const hay = base.gestiones.find((x) => String(x.anio) === g.codigo);
    paso(`gestión ${g.codigo}`, hay, { fecha_inicio: g.desde }, [llama("abrir_gestion", { p_anio: Number(g.codigo), p_fecha_inicio: g.desde })]);
  }

  for (const p of listos.plan) {
    const que = `plan de cuentas ${p.codigo} (${cuentas.length} cuentas, desde el ${p.desde})`;
    const hay = base.planes.find((x) => x.codigo === p.codigo);
    const otro = base.planes.find((x) => x.codigo !== p.codigo && x.vigente_desde);
    const crear = llama("crear_plan", { p_codigo: p.codigo, p_nombre: p.nombre });
    const importar = llama("importar_plan_cuentas", (c) => ({ p_plan_id: c.planId, p_filas: cuentas, p_aplicar: true }));
    const activar = llama("activar_plan", (c) => ({ p_plan_id: c.planId, p_vigente_desde: p.desde }));
    if (otro) { pasos.push({ que, accion: "distinto", motivo: `ya hay otro plan activo: ${otro.codigo}` }); continue; }
    if (!hay) { pasos.push({ que, accion: "crear", llamadas: [crear, importar, activar] }); continue; }
    const enBase = new Map(base.cuentas.filter((c) => c.plan_id === hay.id).map((c) => [c.codigo, c]));
    // En un plan activo, lo que se cambia en pantalla (nombre, rubro, estado, cuentas de más) no detiene ni se pisa. Solo se activa lo que
    // esta carga necesita: una cuenta que ella usa, o un grupo que la contiene.
    const porActivar = [], cambiadas = [];
    const distintas = cuentas.filter((c) => {
      const b = enBase.get(c.codigo);
      if (!b) return true;
      const quiere = cuentaNormal(c), tiene = cuentaNormal(b);
      if (hay.vigente_desde) {
        const activar = quiere.activa && !tiene.activa && usadas.some((u) => u.startsWith(c.codigo));
        if (activar) porActivar.push(b);
        if (tiene.nombre !== quiere.nombre || tiene.rubro_eeff !== quiere.rubro_eeff || (quiere.activa && !tiene.activa && !activar)) cambiadas.push(c.codigo);
        for (const k of ["activa", "nombre", "rubro_eeff"]) tiene[k] = quiere[k];
      }
      return orden(tiene) !== orden(quiere);
    }).map((c) => c.codigo);
    const sobran = enBase.size - (cuentas.length - distintas.length);
    if (!hay.vigente_desde && enBase.size === 0) pasos.push({ que, accion: "crear", llamadas: [importar, activar], planId: hay.id });
    else if (distintas.length || (sobran && !hay.vigente_desde)) pasos.push({ que, accion: "distinto", motivo: `las cuentas no son las del archivo (${distintas.slice(0, 5).join(", ") || `${sobran} de más`})` });
    else if (!hay.vigente_desde) pasos.push({ que, accion: "crear", llamadas: [activar], planId: hay.id });
    else {
      paso(que, hay, { vigente_desde: p.desde }, []);
      const cambios = [cambiadas.length && `con otro nombre, rubro o apagadas: ${cambiadas.join(", ")}`, sobran && `agregadas: ${sobran}`].filter(Boolean);
      if (cambios.length) pasos.push({ que: `cuentas cambiadas en pantalla, se dejan como están (${cambios.join("; ")})`, accion: "aviso" });
      // Los grupos primero (código más corto): la base no deja una cuenta activa bajo un grupo inactivo.
      for (const c of porActivar.sort((a, b) => a.codigo.length - b.codigo.length)) {
        pasos.push({ que: `activar la cuenta ${c.codigo} ${c.nombre}`, accion: "crear",
          llamadas: [llama("cambiar_estado_cuenta", { p_cuenta_id: c.id, p_activa: true, p_motivo: "Carga de la configuración: activa en el plan de cuentas del archivo" })] });
      }
    }
  }

  for (const f of listos.fondo) {
    paso(`fondo ${f.codigo} ${f.nombre}`, base.fondos.find((x) => x.codigo === f.codigo), { nombre: f.nombre, vigente_desde: f.desde },
      [llama("guardar_centro_costo", { p_codigo: f.codigo, p_nombre: f.nombre, p_vigente_desde: f.desde })]);
  }
  for (const s of listos.serie) {
    const hay = base.series.find((x) => x.codigo === s.codigo);
    // Una serie con recibos emitidos ya no está en su número inicial: solo se compara el nombre.
    paso(`serie ${s.codigo}`, hay, { nombre: s.nombre, ...(hay?.usada ? {} : { ultimo: s.valor }) },
      [llama("configurar_serie", { p_codigo: s.codigo, p_nombre: s.nombre, p_ultimo: s.valor })]);
  }
  for (const b of listos.banco) {
    paso(`banco ${b.codigo} ${b.nombre}`, base.cajas.find((x) => x.codigo === b.codigo),
      { nombre: b.nombre, tipo: "banco", moneda: b.moneda, cuenta_codigo: b.cuenta, banco: b.banco, numero_cuenta: b.numero_cuenta, uso: b.valor },
      [llama("guardar_cuenta_bancaria", { p_codigo: b.codigo, p_nombre: b.nombre, p_banco: b.banco, p_numero: b.numero_cuenta, p_moneda: b.moneda, p_cuenta_codigo: b.cuenta, p_uso: b.valor })]);
  }
  for (const k of listos.caja) {
    paso(`caja ${k.codigo} ${k.nombre}`, base.cajas.find((x) => x.codigo === k.codigo), { nombre: k.nombre, tipo: k.valor, moneda: k.moneda, cuenta_codigo: k.cuenta },
      [llama("guardar_caja", { p_codigo: k.codigo, p_nombre: k.nombre, p_tipo: k.valor, p_moneda: k.moneda, p_cuenta_codigo: k.cuenta })]);
    if (k.pasa_a) {
      const destino = base.destinos.find((x) => x.codigo === k.codigo)?.destino;
      paso(`caja ${k.codigo} pasa al banco ${k.pasa_a}`, destino ? { destino } : null, { destino: k.pasa_a },
        [llama("fijar_destino_cierre", { p_caja: k.codigo, p_banco: k.pasa_a })]);
    }
  }
  for (const l of listos.linea) {
    const cod = l.codigo.toUpperCase();
    paso(`línea ${cod}`, base.lineas.find((x) => x.codigo === cod), { nombre: l.nombre }, [llama("guardar_linea", { p_codigo: cod, p_nombre: l.nombre })]);
  }
  // Los feriados nuevos van juntos en un paso, que se anota solo si la llamada responde. guardar_feriados reescribiría el nombre
  // de los que ya existen, así que esos no se mandan.
  const nuevos = [];
  for (const f of listos.feriado) {
    const hay = base.feriados.find((x) => x.fecha === f.desde);
    if (hay) paso(`feriado ${f.desde} ${f.nombre}`, hay, { nombre: f.nombre }, []);
    else nuevos.push({ fecha: f.desde, nombre: f.nombre });
  }
  if (nuevos.length) {
    pasos.push({ que: `guardar ${nuevos.length} feriados: ${nuevos.map((f) => `${f.fecha} ${f.nombre}`).join(", ")}`, accion: "crear",
      llamadas: [llama("guardar_feriados", { p_feriados: nuevos })] });
  }
  for (const d of listos.cuenta_deuda) {
    // «rendir» es una cuenta por cobrar cuyas deudas se rinden (anticipos y fondos a rendir).
    const rinde = d.valor === "rendir", tipo = rinde ? "cobrar" : d.valor;
    paso(`cuenta de deudas ${d.codigo} (${d.valor})`, base.cuentasDeuda.find((x) => x.cuenta_codigo === d.codigo), { tipo, rinde },
      [llama("marcar_cuenta_deuda", { p_cuenta: d.codigo, p_tipo: tipo, p_rinde: rinde })]);
  }

  const fijarUso = (c) => {
    if (c.uso) paso(`  uso «${c.uso}» a ${c.codigo}`, base.conceptos.find((x) => x.uso === c.uso), { codigo: c.codigo }, [llama("fijar_uso_concepto", { p_uso: c.uso, p_concepto: c.codigo })]);
  };
  // La regla y el precio que puso la carga son los de la fecha «desde»: lo que se cambie después en pantalla tiene otra fecha.
  const pasoDesde = (que, reglas, c, leer, quiere, llamadas) => {
    const suya = reglas.filter((r) => r.vigente_desde === c.desde);
    if (reglas.length && !suya.length) return pasos.push({ que, accion: "distinto", motivo: `ya tiene regla y ninguna desde el ${c.desde}` });
    paso(que, suya.length ? leer(suya) : null, quiere, llamadas);
  };
  for (const c of listos.concepto) {
    const hay = base.conceptos.find((x) => x.codigo.toLowerCase() === c.codigo.toLowerCase());
    paso(`concepto ${c.codigo} ${c.nombre}`, hay, {
      codigo: c.codigo, nombre: c.nombre, naturaleza: c.naturaleza, serie: c.serie, fondo: c.fondo, exige_persona: c.persona, activo: true,
      importe_libre: c.libre, roles_habilitados: c.roles, precio_estable: c.estable,
    }, [llama("guardar_concepto", {
      p_codigo: c.codigo, p_nombre: c.nombre, p_naturaleza: c.naturaleza, p_serie: c.serie, p_fondo: c.fondo, p_exige_persona: c.persona, p_activo: true,
      p_importe_libre: c.libre, p_roles: c.roles, p_precio_estable: c.estable, p_crear: true,
    })]);

    if (c.especial === "deuda") fijarUso(c); // la base solo admite la regla de una deuda en el concepto que ya tiene el uso
    if (c.especial) {
      const sentido = c.uso === "deuda_entrada" ? "entrada" : "salida";
      const [primera, segunda] = c.cuentas;
      const leer = (ls) => cuentasDeDiferencia(ls, c.especial === "deuda" ? "obligacion" : "destino") ?? {};
      pasoDesde(`  regla ${c.cuentas.join(" + ")} de ${c.codigo}`, base.reglas.filter((r) => r.concepto === c.codigo && r.sentido === sentido && r.moneda === null), c, leer,
        { ganancia: primera, perdida: segunda },
        [llama("guardar_regla", { p_concepto: c.codigo, p_sentido: sentido, p_moneda: null, p_vigente_desde: c.desde, p_lineas: c.especial === "deuda"
          ? lineasDeDeuda(sentido, primera, segunda)
          : lineasDeTraspaso(primera, segunda) })]);
    }
    if (!c.especial) {
      // Orden: la regla con su reparto y después el precio (plan-reglas-hojas.md). Al revés, el precio puede quedar sin reparto.
      const reglas = base.reglas.filter((r) => r.concepto === c.codigo && r.cuenta_codigo);
      pasoDesde(`  cuenta ${c.cuenta} de ${c.codigo}${c.reparto ? " con reparto" : ""}`, reglas, c, (ls) => ls[0],
        { cuenta_codigo: c.cuenta, con_persona: c.ctaPersona, con_fondo: c.conFondo, fondos: c.reparto },
        [llama("guardar_regla_simple", { p_concepto: c.codigo, p_cuenta: c.cuenta, p_con_persona: c.ctaPersona, p_con_fondo: c.conFondo && !c.reparto, p_fondos: c.reparto, p_vigente_desde: c.desde })]);
    }

    if (!c.libre) {
      const precios = base.tarifas.filter((t) => t.concepto === c.codigo);
      const t = precios.find((x) => x.vigente_desde === c.desde);
      const que = `  precio Bs ${c.centavos / 100} de ${c.codigo} desde el ${c.desde}`;
      if (!t && precios.length) pasos.push({ que, accion: "distinto", motivo: "el concepto ya tiene precio con otra fecha" });
      else paso(que, t && { centavos: Math.round(Number(t.precio) * 100) }, { centavos: c.centavos },
        [llama("guardar_tarifa", { p_concepto: c.codigo, p_vigente_desde: c.desde, p_precio: c.centavos / 100, p_fondos: c.reparto })]);
    }
    if (c.especial !== "deuda") fijarUso(c);
    if (c.requisito) paso(`  requisito «${c.requisito}» a ${c.codigo}`, hay?.requisito ? hay : null, { requisito: c.requisito },
      [llama("fijar_requisito_concepto", { p_concepto: c.codigo, p_requisito: c.requisito })]);
  }

  for (const a of listos.articulo) {
    const que = `artículo ${a.codigo} ${a.nombre} (Bs ${a.centavos / 100})`;
    const quiere = { nombre: a.nombre, centavos: a.centavos, fondo: a.fondo, cuenta_inventario: a.cuenta_inventario, cuenta_venta: a.cuenta_venta, cuenta_costo: a.cuenta_costo };
    const igualCodigo = (x) => x.codigo.toLowerCase() === a.codigo.toLowerCase();
    const hay = base.articulos.find(igualCodigo);
    const concepto = base.conceptos.find(igualCodigo);
    if (!hay && concepto) { pasos.push({ que, accion: "distinto", motivo: "ya hay un concepto con ese código que no es un artículo" }); continue; }
    // El primer precio y la primera regla, que son los que puso la carga: los cambios posteriores de la pantalla no detienen.
    const primeros = (filas) => filas.filter((x) => x.concepto === hay?.codigo)
      .sort((x, y) => x.vigente_desde.localeCompare(y.vigente_desde)).filter((x, _, l) => x.vigente_desde === l[0].vigente_desde);
    const regla = primeros(base.reglas.filter((r) => r.sentido === "entrada"));
    paso(que, hay && {
      nombre: hay.nombre, centavos: Math.round(Number(primeros(base.tarifas)[0]?.precio) * 100), fondo: concepto?.fondo, cuenta_inventario: hay.cuenta,
      cuenta_venta: regla.find((r) => r.lado === "haber" && r.importe === "total")?.cuenta_codigo,
      cuenta_costo: regla.find((r) => r.lado === "debe" && r.importe === "costo")?.cuenta_codigo,
    }, quiere, [llama("crear_articulo", { p_datos: {
      codigo: a.codigo, nombre: a.nombre, fondo: a.fondo, precio: a.centavos / 100,
      cuenta_inventario: a.cuenta_inventario, cuenta_venta: a.cuenta_venta, cuenta_costo: a.cuenta_costo,
    } })]);
  }
  return pasos;
}

// Nada de lo secreto sale por pantalla, aunque el cliente lo meta dentro de un mensaje de error.
export const tapar = (texto, secretos) => secretos.filter(Boolean).reduce((t, s) => t.split(s).join("***"), String(texto));
