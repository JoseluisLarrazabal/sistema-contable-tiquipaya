"use server";

import { crearAccion } from "@/lib/accion";
import { contabilizarTodo, textoResumen, type Lote } from "@/lib/contabilizar";

const accion = crearAccion("libros", "/contabilidad", "CON", "ADM");
const ops = (n: number) => `${n} ${n === 1 ? "operación" : "operaciones"}`;

// La misma función que usa Configuración: contabiliza TODAS las operaciones sin asiento (no solo las del periodo que se ve), en lotes.
// Lo que no pasa queda con su motivo en el aviso del libro. Si un lote falla después de otros que guardaron, se dice cuántas se hicieron y la pantalla se refresca.
export const contabilizarDesdeLibro = accion(async (_f, rpc) => textoResumen(await contabilizarTodo(() => rpc("contabilizar_pendientes", { p_limite: 200 }) as Promise<Lote>), ops));
