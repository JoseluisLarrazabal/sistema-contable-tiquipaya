"use client";

import { useState } from "react";
import { escribe, type Rol } from "@/lib/menu";
import type { AsientoLista, Opciones } from "./datos";
import { Formulario } from "./formulario";
import { Lista } from "./lista";

export function Asientos({ usuario, rol, mes, actual, primero, opciones, lista }: {
  usuario: string; rol: Rol; mes: string; actual: string; primero: string; opciones: Opciones | null; lista: AsientoLista[] | null;
}) {
  const [registrados, setRegistrados] = useState(0); // al registrar, la lista se relee
  return (
    <>
      {escribe(rol) && <Formulario usuario={usuario} inicial={opciones} alRegistrar={() => setRegistrados((n) => n + 1)} />}
      <Lista key={mes} rol={rol} mes={mes} actual={actual} primero={primero} inicial={lista} version={registrados} />
    </>
  );
}
