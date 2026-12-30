import test from "node:test";
import assert from "node:assert/strict";
import { argumentos, atajos, busquedaParaArchivo, cambioParaArchivo, enlace, importe, leerFiltros, marca, periodo, queHizo, rutaBitacora, textoCambio, vacio, type Fila } from "./bitacora.ts";

const ID = "0a1b2c3d-0000-4000-8000-00000000000a";
const HOY = "2026-12-29";
const fila = (x: Partial<Fila>): Fila => ({ clave: "1", tipo: "dinero", fecha: HOY, hora: "10:00:00", usuario: "Ana", ...x });

test("los filtros de la URL: lo que no sirve se avisa, no llega a la base", () => {
  assert.deepEqual(leerFiltros({}, HOY), { filtros: { cursor: undefined }, errores: [] });
  assert.deepEqual(leerFiltros({ desde: "2026-12-01", hasta: HOY, u: ID.toUpperCase(), t: "m:Cajas y recibos", q: " 4821 KTR ", c: "1.3.x" }, HOY),
    { filtros: { desde: "2026-12-01", hasta: HOY, usuario: ID, tipo: "m:Cajas y recibos", q: "4821 KTR", cursor: "1.3.x" }, errores: [] });
  const mal = leerFiltros({ desde: "2026-02-30", hasta: "2026-12-30", u: "x", t: "otro", q: "ab" }, HOY);
  assert.equal(mal.errores.length, 5);
  assert.match(mal.errores[1], /todavía no llega/);
  assert.match(leerFiltros({ desde: "2026-12-10", hasta: "2026-12-01" }, HOY).errores[0], /posterior/);
  assert.equal(leerFiltros({ t: "toString" }, HOY).errores.length, 1);
});

test("sin fechas, hoy; con solo «Hasta», todo lo anterior", () => {
  assert.deepEqual(periodo({}, HOY), { desde: HOY, hasta: HOY });
  assert.deepEqual(periodo({ desde: "2026-12-01" }, HOY), { desde: "2026-12-01", hasta: HOY });
  assert.deepEqual(periodo({ hasta: "2026-12-01" }, HOY), { desde: null, hasta: "2026-12-01" });
  assert.deepEqual(argumentos({ q: "abc" }, HOY), { p_desde: HOY, p_hasta: HOY, p_usuario: null, p_tipo: null, p_texto: "abc" });
});

test("los enlaces conservan los filtros", () => {
  assert.equal(rutaBitacora({}), "/bitacora");
  assert.equal(rutaBitacora({ q: "Juan Pérez", cursor: "1.3.x" }, "/bitacora/excel"), "/bitacora/excel?q=Juan+P%C3%A9rez&c=1.3.x");
});

test("los atajos marcan uno solo y vuelven al comienzo", () => {
  const hoy = atajos({ tipo: "dinero", cursor: "1.3.x" }, HOY, HOY);
  assert.deepEqual(hoy.map((a) => [a.etiqueta, a.activo]), [["Hoy", true], ["Ayer", false], ["Este mes", false], ["Todo", false]]);
  assert.equal(hoy[0].ruta, "/bitacora?t=dinero");
  assert.equal(hoy[1].ruta, "/bitacora?desde=2026-12-28&hasta=2026-12-28&t=dinero");
  assert.equal(atajos({ desde: "2026-11-20", hasta: HOY }, HOY, "2026-11-20")[3].activo, true);
});

test("sin filas: se dice de qué período y si hay filtros", () => {
  assert.equal(vacio({}, HOY), "No hubo actividad el 29/12/2026.");
  assert.equal(vacio({ desde: "2026-12-01" }, HOY), "No hubo actividad entre el 01/12/2026 y el 29/12/2026.");
  assert.equal(vacio({ q: "abc" }, HOY), "Nada coincide con los filtros el 29/12/2026.");
});

test("qué hizo cada quien, en palabras", () => {
  assert.equal(queHizo(fila({ que: "cobro", recibo: "HR-2026-000001" })), "Cobró · HR-2026-000001");
  assert.equal(queHizo(fila({ tipo: "anulacion", que: "egreso", recibo: "EG-2026-000002" })), "Anuló el egreso EG-2026-000002");
  assert.equal(queHizo(fila({ tipo: "anulacion", que: "asiento", numero: 4, fecha_asiento: HOY })), "Anuló el asiento N.º 4 del 29/12/2026");
  assert.equal(queHizo(fila({ tipo: "asiento", que: "ajuste", numero: 5, fecha_asiento: HOY })), "Registró el asiento N.º 5 del 29/12/2026 (ajuste)");
  assert.equal(queHizo(fila({ tipo: "impresion", que: "recibo", recibo: "HR-2026-000001" })), "Imprimió el recibo HR-2026-000001");
  assert.equal(queHizo(fila({ tipo: "impresion", que: "hoja", copia: true, recibo: "HR-2026-000001" })), "Imprimió una copia de la hoja de ruta HR-2026-000001");
  assert.equal(queHizo(fila({ tipo: "impresion", que: "recibo", copia: true, recibo: "HR-2026-000001" })), "Imprimió una copia del recibo HR-2026-000001");
  assert.equal(queHizo(fila({ tipo: "cambio", accion: "Creó", objeto: "Persona", registro: "S-1 · Ana" })), "Creó · Persona: S-1 · Ana");
});

test("el archivo no lleva datos personales completos", () => {
  assert.deepEqual(cambioParaArchivo({ campo: "Documento", antes: "1234567", despues: "7654321" }), { campo: "Documento", antes: "****567", despues: "****321" });
  assert.equal(cambioParaArchivo({ campo: "C.I.", antes: null, despues: "1234567" }).despues, "****567");
  for (const campo of ["Teléfono", "Celular", "Direccion", "Dirección", "Fecha de nacimiento"])
    assert.deepEqual(cambioParaArchivo({ campo, antes: null, despues: "70000000" }), { campo, antes: null, despues: "no se incluye" });
  assert.equal(cambioParaArchivo({ campo: "Nombre", antes: null, despues: "Ana" }).despues, "Ana");
  assert.equal(busquedaParaArchivo("1234567"), "****567");
  assert.equal(busquedaParaArchivo("1234567 CB"), "******* CB");
  for (const q of ["E1234567", "1234567 CBBA", "1234567-1A CB", "+59170712345", "CI 1234567"]) assert.equal(busquedaParaArchivo(q), "*".repeat(q.length - 3) + q.slice(-3));
  for (const q of ["4821 KTR", "1234ABC", "HR 123", "IN-2026-000009", "Mamani"]) assert.equal(busquedaParaArchivo(q), q);
});

test("el asiento hecho después de cobrar se lee como contabilización", () => {
  assert.equal(queHizo(fila({ tipo: "asiento", que: "contabilizacion", recibo: "HR-2026-000001" })), "Contabilizó el recibo HR-2026-000001");
  assert.equal(queHizo(fila({ tipo: "asiento", que: "contabilizacion", anulacion: true, recibo: "HR-2026-000001" })), "Contabilizó la anulación del recibo HR-2026-000001");
});

test("anulaciones y eliminaciones se marcan con texto; enlace e importe", () => {
  assert.equal(marca(fila({ tipo: "anulacion" })), "Anulación");
  assert.equal(marca(fila({ anulado: true })), "Anulado después");
  assert.equal(marca(fila({ tipo: "cambio", accion: "Eliminó" })), "Eliminación");
  assert.equal(marca(fila({})), null);
  assert.deepEqual(enlace(fila({ asiento_id: ID, persona_id: ID })), { ruta: `/contabilidad/asientos/${ID}`, texto: "Ver asiento" });
  assert.equal(enlace(fila({ vehiculo_id: ID, persona_id: ID }))?.ruta, `/socios/vehiculo/${ID}`);
  assert.equal(enlace(fila({})), null);
  assert.equal(importe(1234.5, "BOB"), "Bs 1.234,50");
  assert.equal(importe(10, "USD"), "USD 10,00");
  assert.equal(textoCambio("Modificó", { campo: "Nombre", antes: "A", despues: null }), "antes A, ahora vacío");
  assert.equal(textoCambio("Eliminó", { campo: "Nombre", antes: "A", despues: null }), "A");
});
