"use client";

import { useState } from "react";
import type { Rol } from "@/lib/menu";
import type { AsientoLista, Opciones } from "./datos";
import { Formulario } from "./formulario";
import { Lista } from "./lista";

export function Asientos({ usuario, rol, mes, actual, opciones, lista }: {
  usuario: string; rol: Rol; mes: string; actual: string; opciones: Opciones | null; lista: AsientoLista[] | null;
}) {
  const [registrados, setRegistrados] = useState(0); // al registrar, la lista se relee
  return (
    <>
      {rol === "CON" ? <Formulario usuario={usuario} inicial={opciones} alRegistrar={() => setRegistrados((n) => n + 1)} />
        : <div className="caja"><p>Los asientos los registra Contabilidad. Con tu rol puedes consultarlos y anularlos.</p></div>}
      <Lista key={mes} rol={rol} mes={mes} actual={actual} inicial={lista} version={registrados} />
    </>
  );
}
