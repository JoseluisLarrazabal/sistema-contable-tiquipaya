import { test } from "node:test";
import assert from "node:assert/strict";
import { arqueosDelDia, avisoPosterior, avisoSinContar, avisosDePase, glosaPase, pasesDe, puedeQuedar, pasoCaja, pendientesDeCierre, sinDiaPorPrecerrar, avisoReapertura, sinDiaMisCajas, tarjetaAjustada, rutaArqueo, type CajaCierre } from "./cierre.ts";

const caja = (x: Partial<CajaCierre>): CajaCierre => ({
  caja_id: "c1", codigo: "ING", nombre: "Caja ingresos", moneda: "BOB", saldo: "10000.00", requerida: true, conteo_id: "k", contado: "9980.00",
  diferencia: "-20.00", sirve: true, cerrado: true, destino_id: "b", destino_nombre: "Banco", importe: "9980.00", posterior: 0, ...x,
});

test("el ejemplo del CEO: pasan 9.980 y quedan 20", () => {
  assert.deepEqual(avisosDePase([caja({})], "2027-01-01"), ["Pasan Bs 9.980,00 de Caja ingresos a Banco con fecha 01/01/2027 y la caja queda en Bs 20,00."]);
  assert.deepEqual(pasesDe([caja({})], "2027-01-01", () => glosaPase("2026-12-31")),
    { c1: { importe: 9980, destino: "b", fecha: "2027-01-01", glosa: "Pase del cierre del día 31/12/2026" } });
  assert.deepEqual(pasesDe([caja({ importe: 0 })], "2027-01-01", () => "x"), {});
});

test("lo posterior al día que se cierra se aparta antes de contar", () => {
  assert.equal(avisoPosterior("500.00", "BOB", "2026-12-20"), "Bs 500,00 son de operaciones posteriores al 20/12/2026: apártalos antes de contar.");
  assert.match(avisoPosterior(-30, "BOB", "2026-12-20")!, /salieron Bs 30,00 .* corto/);
  assert.equal(avisoPosterior("0.00", "BOB", "2026-12-20"), null);
  assert.equal(avisoPosterior(null, "BOB", "2026-12-20"), null);
});

test("solo el ahorro se puede dejar en la caja", () => {
  assert.equal(puedeQuedar(caja({})), false);
  assert.equal(puedeQuedar(caja({ requerida: false })), true);
  assert.equal(puedeQuedar(caja({ requerida: false, importe: 0 })), false);
});

test("sin destino se dice que la plata se queda; en cero no se dice nada", () => {
  assert.match(avisosDePase([caja({ importe: 0, destino_id: null })], "2027-01-01")[0], /no tiene banco de destino\): queda con Bs 10\.000,00/);
  assert.deepEqual(avisosDePase([caja({ importe: 0, saldo: 0 })], "2027-01-01"), []);
});

test("si después ya salió ahorro, se dice lo que de verdad queda", () => {
  const c = { requerida: false, saldo: 200, posterior: -50 };
  assert.match(avisosDePase([caja({ ...c, importe: 150 })], "2027-01-01")[0], /^Pasan Bs 150,00 .* queda en Bs 0,00\.$/);
  assert.match(avisosDePase([caja({ ...c, importe: 0 })], "2027-01-01")[0], /queda con Bs 150,00\.$/);
});

test("sin el arqueo cerrado no se anuncia lo que pasará", () => {
  assert.deepEqual(avisosDePase([caja({ sirve: false, importe: 0 })], "2027-01-01"), []);
  assert.deepEqual(avisosDePase([caja({ cerrado: false, importe: 0 })], "2027-01-01"), []);
});

test("qué impide cerrar", () => {
  assert.equal(pasoCaja(caja({ sirve: false })), "sin_contar");
  assert.equal(pasoCaja(caja({ cerrado: false })), "sin_cerrar");
  assert.equal(pasoCaja(caja({ requerida: false, sirve: false })), "no_requiere");
  assert.deepEqual(pendientesDeCierre([caja({}), caja({ sirve: false }), caja({ cerrado: false })]),
    ["Falta contar Caja ingresos después del precierre.", "Falta cerrar el arqueo de Caja ingresos."]);
});

test("«Regularizado» no se dice mientras la caja siga en la lista de diferencias", () => {
  const c = caja({ contado: "9980.00", saldo: "9980.00", diferencia: "-20.00" });
  assert.equal(tarjetaAjustada(c, []), "Regularizado");
  assert.equal(tarjetaAjustada(c, [{ caja_id: "c1" }]), "Sin regularizar");
  assert.equal(tarjetaAjustada(caja({}), []), null);
});

test("la fecha del pase se anuncia solo si el cierre fue antes de hoy", () => {
  const cierre = (fecha: string, pase: string) => ({ fecha, hora: "", usuario: null,
    pases: [{ caja: "Caja", banco: "Banco", moneda: "BOB" as const, importe: "1.00", recibo: "TR 000001", fecha: pase, anulado: false, id: "p1", antes: null, motivo: null, sugerida: null }] });
  // Cerrado hoy: el pase es de mañana y no se anuncia.
  assert.match(sinDiaPorPrecerrar({ hoy: "2026-12-22", ultimo_cierre: cierre("2026-12-22", "2026-12-23") }), /hoy ya está cerrado/);
  // Cerrado el sábado, visto el domingo.
  assert.match(sinDiaPorPrecerrar({ hoy: "2026-12-20", ultimo_cierre: cierre("2026-12-19", "2026-12-21") }), /lleva fecha 21\/12\/2026/);
  // Carnaval 2027: cerrado el viernes 5 de febrero, el pase es del miércoles 10, no del lunes.
  for (const hoy of ["2027-02-06", "2027-02-09"])
    assert.match(sinDiaPorPrecerrar({ hoy, ultimo_cierre: cierre("2027-02-05", "2027-02-10") }), /lleva fecha 10\/02\/2027, y lo de hoy entra en el cierre de ese día/);
  assert.match(sinDiaPorPrecerrar({ hoy: "2026-12-22", ultimo_cierre: null }), /hoy ya está cerrado/);
});

test("la auxiliar sin día por precerrar: por el pase de un cierre anterior o porque ya cerró hoy", () => {
  assert.match(sinDiaMisCajas({ fecha: "2027-07-19", cajas: "Caja" }), /pase de un cierre anterior de tus cajas lleva fecha 19\/07\/2027/);
  assert.match(sinDiaMisCajas(null), /tus cajas de hoy ya están cerradas/);
});

test("reabrir no promete operaciones de un día que el cierre general ya cubre", () => {
  assert.equal(avisoReapertura("tus cajas", "2027-07-21", null), "Se reabrió: tus cajas vuelven a recibir operaciones.");
  assert.equal(avisoReapertura("esas cajas", "2027-07-21", "2027-07-20"), "Se reabrió: esas cajas vuelven a recibir operaciones.");
  for (const barrera of ["2027-07-21", "2027-07-23"])
    assert.match(avisoReapertura("tus cajas", "2027-07-21", barrera), /solo entran operaciones con fecha posterior/);
});

test("una caja que no frena el cierre y quedó sin contar con dinero lo dice; contada o en cero, no", () => {
  const ahorro = { requerida: false, sirve: false, cerrado: false, saldo: "25.00" };
  assert.equal(avisoSinContar(caja(ahorro)), "Sin contar: Bs 25,00. No frena el cierre");
  assert.equal(avisoSinContar(caja({ ...ahorro, sirve: true })), null); // hay un conteo válido
  assert.equal(avisoSinContar(caja({ ...ahorro, saldo: "0.00" })), null);
  assert.equal(avisoSinContar(caja({ ...ahorro, requerida: true })), null); // esa sí frena: «Falta contar»
});

test("los arqueos del día: salen los cerrados y se dice cuál falta", () => {
  const cajas = [
    caja({ nombre: "Principal", conteo_id: "c1", requerida: true, sirve: true, cerrado: true }),
    caja({ nombre: "Auxiliar", conteo_id: "c2", requerida: true, sirve: true, cerrado: false }),
    caja({ nombre: "Delegado", conteo_id: null, requerida: true, sirve: false, cerrado: false }),
    caja({ nombre: "Ahorro", conteo_id: null, requerida: false, sirve: false, cerrado: false, saldo: 30 }),
    caja({ nombre: "Vacía", conteo_id: null, requerida: false, sirve: false, cerrado: false, saldo: 0 }),
  ];
  assert.deepEqual(arqueosDelDia(cajas), {
    arqueos: ["c1"],
    faltan: ["Auxiliar (falta cerrar el arqueo)", "Delegado (falta contar)", "Ahorro (falta contar)"],
  });
});

test("el enlace al arqueo lleva el día solo para terminar uno anterior", () => {
  assert.equal(rutaArqueo("c1"), "/caja/arqueo?caja=c1");
  assert.equal(rutaArqueo("c1", "2026-12-29"), "/caja/arqueo?caja=c1&dia=2026-12-29");
});
