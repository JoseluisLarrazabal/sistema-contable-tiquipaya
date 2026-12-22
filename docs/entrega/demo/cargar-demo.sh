#!/usr/bin/env bash
# DEMO-01: Carga local de datos ficticios usando las funciones del sistema.
# Uso: bash docs/entrega/demo/cargar-demo.sh
# Solo permite la base local de Supabase (127.0.0.1 / localhost, puerto 54522 por defecto).
set -euo pipefail

DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ROOT="$(cd "$DIR/../../.." && pwd)"
DB="${DB_URL:-postgresql://postgres:postgres@127.0.0.1:54522/postgres}"
SUPABASE_BIN="${SUPABASE_BIN:-$ROOT/node_modules/.bin/supabase}"

if [[ -n "${VERCEL:-}" || -n "${CI_PROD:-}" ]]; then
  echo "ERROR: DEMO-01 no puede ejecutarse en producción." >&2
  exit 1
fi

if [[ ! "$DB" =~ ^postgresql://[^@]+@(127\.0\.0\.1|localhost)(:[0-9]+)?/ ]]; then
  echo "ERROR: DB_URL debe apuntar a localhost o 127.0.0.1 (recibido: $DB)." >&2
  exit 1
fi

if ! command -v psql >/dev/null 2>&1; then
  echo "ERROR: psql no está instalado en PATH." >&2
  exit 1
fi

ORG="dddddddd-0000-4000-8000-000000000001"
ADM="dddddddd-0000-4000-8000-0000000000a1"
CON="dddddddd-0000-4000-8000-0000000000c1"
AUX="dddddddd-0000-4000-8000-0000000000b1"

# Re-ejecución segura: si la org demo ya existe, se reinicia la base local (solo local).
if psql "$DB" -Atc "select 1 from app.org where id = '$ORG'" 2>/dev/null | grep -q 1; then
  if [[ ! -x "$SUPABASE_BIN" ]]; then
    echo "ERROR: la org demo ya existe y no se encontró supabase CLI para limpiar ($SUPABASE_BIN)." >&2
    exit 1
  fi
  echo "La org demo ya existe; reiniciando la base local..."
  (cd "$ROOT" && "$SUPABASE_BIN" db reset >/dev/null)
fi

echo "Cargando DEMO-01 en base local..."

SQL_FILE="$(mktemp)"
trap 'rm -f "$SQL_FILE"' EXIT

python3 - "$DIR" "$ORG" "$ADM" "$CON" "$AUX" > "$SQL_FILE" <<'PYEOF'
import csv
import json
import sys
from pathlib import Path

demo_dir = Path(sys.argv[1])
org_id, adm_id, con_id, aux_id = sys.argv[2:6]
role_ids = {"ADM": adm_id, "CON": con_id, "AUX": aux_id}


def q(val):
    return "'" + str(val).replace("'", "''") + "'"


def read_csv(name):
    path = demo_dir / name
    if not path.exists():
        return []
    with open(path, encoding="utf-8", newline="") as f:
        return list(csv.DictReader(f))


def clean(row, key):
    return (row.get(key) or "").strip()


def sql_bool(val, default=False):
    t = str(val).strip().upper()
    if t == "TRUE":
        return "true"
    if t == "FALSE":
        return "false"
    return "true" if default else "false"


def persona_expr(codigo):
    return f"(select id from app.persona where org_id = {q(org_id)}::uuid and codigo = {q(codigo)})"


def linea_expr(codigo):
    return f"(select id from app.linea where org_id = {q(org_id)}::uuid and codigo = {q(codigo)})"


def vehiculo_expr(codigo):
    return f"(select id from app.vehiculo where org_id = {q(org_id)}::uuid and codigo = {q(codigo)})"


def claims(uid):
    return "select set_config('request.jwt.claims', " + q(json.dumps({"sub": uid, "role": "authenticated"})) + ", true);"


usuarios = read_csv("usuarios.csv")
socios = read_csv("socios.csv")
vehiculos = read_csv("vehiculos.csv")
conceptos = read_csv("conceptos.csv")
tarifas = read_csv("tarifas.csv")
fondos = read_csv("fondos.csv")
reglas = read_csv("reglas.csv")
operaciones = read_csv("operaciones.csv")
cambios_placa = read_csv("cambios_placa.csv")
transferencias = read_csv("transferencias.csv")
bajas = read_csv("bajas.csv")

lines = ["\\o /dev/null", "begin;"]

# Usuarios de Auth: mismo mecanismo que supabase/demo.sql (no hay registro público).
for u in usuarios:
    uid = role_ids[u["rol"]]
    lines.append(f"""
insert into auth.users (instance_id, id, aud, role, email, encrypted_password, email_confirmed_at,
  raw_app_meta_data, raw_user_meta_data, created_at, updated_at,
  confirmation_token, recovery_token, email_change_token_new, email_change)
values ('00000000-0000-0000-0000-000000000000', {q(uid)}::uuid, 'authenticated', 'authenticated',
  {q(u['email'])}, extensions.crypt('Demo-demo-2026', extensions.gen_salt('bf')), now(),
  '{{"provider":"email","providers":["email"]}}', '{{}}', now(), now(), '', '', '', '');

insert into auth.identities (id, user_id, provider_id, provider, identity_data, last_sign_in_at, created_at, updated_at)
values ({q(uid)}::uuid, {q(uid)}::uuid, {q(uid)}, 'email',
  jsonb_build_object('sub', {q(uid)}, 'email', {q(u['email'])}, 'email_verified', true), now(), now(), now());
""")

# Org y rol ADM inicial (bootstrap del sistema); el resto de roles con la RPC asignar_rol.
lines.append(f"insert into app.org (id, nombre) values ({q(org_id)}::uuid, 'Sindicato Demo (ficticio)');")
lines.append(f"insert into app.usuario_rol (org_id, user_id, rol) values ({q(org_id)}::uuid, {q(adm_id)}::uuid, 'ADM');")

lines.append(claims(adm_id))
for u in usuarios:
    if u["rol"] != "ADM":
        lines.append(f"select public.asignar_rol({q(role_ids[u['rol']])}::uuid, {q(u['rol'])}::app.rol);")

for serie, nombre in [("HR", "Hoja de Ruta"), ("AH", "Ahorro"), ("MV", "Materiales y Varios"), ("EG", "Egresos")]:
    lines.append(f"select public.configurar_serie({q(serie)}, {q(nombre)}, 0);")

lines.append(claims(con_id))
lines.append(f"""
do $$
declare
  v_anio int;
begin
  select extract(year from app.hoy({q(org_id)}::uuid))::int into v_anio;
  perform public.abrir_gestion(v_anio);
  perform public.abrir_gestion(v_anio + 1);
end $$;
""")

plan_rows = read_csv("plan-cuentas.csv")
plan_json = json.dumps([
    {
        "codigo": r["codigo"],
        "nombre": r["nombre"],
        "naturaleza": r["naturaleza"],
        "clase": r["clase"],
        "imputable": sql_bool(r["imputable"]) == "true",
        "requiere_auxiliar": sql_bool(r["requiere_auxiliar"]) == "true",
        "moneda": r["moneda"] or "BOB",
    }
    for r in plan_rows
], ensure_ascii=False)

lines.append(f"""
do $$
declare
  v_plan uuid;
  v_err record;
begin
  v_plan := public.crear_plan('DEMO-V1', 'Plan de cuentas ficticio DEMO-01');
  for v_err in select * from public.importar_plan_cuentas(v_plan, {q(plan_json)}::jsonb, true) loop
    raise exception 'Error importando plan fila % (%): %', v_err.fila, v_err.codigo, v_err.error;
  end loop;
  perform public.activar_plan(v_plan, '2026-01-01');
end $$;
""")

for f in fondos:
    lines.append(f"select public.guardar_centro_costo({q(f['codigo'])}, {q(f['nombre'])}, {q(f['vigente_desde'])}::date);")

lines.append("select public.guardar_caja('ING', 'Caja Ingresos Bs (Demo)', 'ingresos', 'BOB', '11');")
lines.append("select public.guardar_caja('AHO', 'Caja Ahorro Bs (Demo)', 'ahorro', 'BOB', '12');")

for c in conceptos:
    fondo_sql = q(c["fondo"]) if clean(c, "fondo") else "null"
    roles = [r for r in clean(c, "roles_habilitados").split(";") if r]
    roles_sql = "array[" + ",".join(q(r) for r in roles) + "]::text[]"
    lines.append(
        f"select public.guardar_concepto({q(c['codigo'])}, {q(c['nombre'])}, {q(c['naturaleza'])}, "
        f"{q(c['serie'])}, {fondo_sql}, {sql_bool(c['exige_persona'])}, {sql_bool(c['activo'], True)}, "
        f"{sql_bool(c['importe_libre'], True)}, {roles_sql});"
    )
for c in conceptos:
    if clean(c, "uso"):
        lines.append(f"select public.fijar_uso_concepto({q(clean(c, 'uso'))}, {q(c['codigo'])});")

for t in tarifas:
    lines.append(
        f"select public.guardar_tarifa({q(t['concepto'])}, {q(t['vigente_desde'])}::date, {t['precio']}::numeric);"
    )

for r in reglas:
    lines.append(
        f"select public.guardar_regla({q(r['concepto'])}, {q(r['sentido'])}, null, '2026-01-01', {q(r['regla_json'])}::jsonb);"
    )

# Líneas, socios, vehículos y cambios de historia con RPCs públicas.
lineas_unicas = sorted(
    {clean(v, "linea") for v in vehiculos if clean(v, "linea")}
    | {clean(s, "linea") for s in socios if clean(s, "linea")}
)
for lin in lineas_unicas:
    lines.append(f"select public.guardar_linea({q(lin)}, {q('Linea ' + lin)});")

for s in socios:
    tel = q(s["telefono"]) if clean(s, "telefono") else "null"
    lines.append(
        f"select public.guardar_persona(null, {q(s['codigo'])}, {q(s['nombre'])}, {q(s['documento'])}, "
        f"{q(s['tipo'])}, {tel}, {sql_bool(s['es_proveedor'])}, false, {sql_bool(s['es_cliente'])});"
    )
    if clean(s, "linea"):
        lines.append(
            f"select public.afiliar({persona_expr(s['codigo'])}, {linea_expr(clean(s, 'linea'))}, '2026-01-01');"
        )

for v in vehiculos:
    titular = clean(v, "titular_codigo")
    lines.append(
        f"select public.registrar_vehiculo({q(v['codigo'])}, {q(v['modalidad'])}, {linea_expr(clean(v, 'linea'))}, "
        f"{q(v['placa'])}, {persona_expr(titular)}, {q(v['desde'])}::date);"
    )

for c in cambios_placa:
    lines.append(
        f"select public.cambiar_placa({vehiculo_expr(c['vehiculo_codigo'])}, {q(c['placa_nueva'])}, "
        f"{q(c['desde'])}::date, {q(c['motivo'])});"
    )
for t in transferencias:
    lines.append(
        f"select public.transferir_vehiculo({vehiculo_expr(t['vehiculo_codigo'])}, {persona_expr(t['persona_codigo'])}, "
        f"{q(t['desde'])}::date, {q(t['motivo'])});"
    )
for b in bajas:
    lines.append(
        f"select public.dar_baja_vehiculo({vehiculo_expr(b['vehiculo_codigo'])}, {q(b['fecha'])}::date, {q(b['motivo'])});"
    )

# Operaciones del día ficticio: cobros de hoja/ahorro con cobrar_hojas y el resto con la función de registro del sistema.
importe_libre = {c["codigo"] for c in conceptos if sql_bool(c["importe_libre"], True) == "true"}
materiales = {c["codigo"] for c in conceptos if clean(c, "naturaleza") == "material"}
op_index = 1
for op in operaciones:
    op_id = clean(op, "id") or f"DEMO-OP-{op_index:04d}"
    op_index += 1
    if clean(op, "tipo") == "cobro_hojas":
        semanas = int(clean(op, "semanas") or "1")
        ahorro = clean(op, "ahorro")
        ahorro_sql = f"{ahorro}::numeric" if ahorro else "null"
        clave = f"11111111-1111-4111-8111-{op_index:012d}"
        lines.append(f"""
do $$
declare
  v_org uuid := {q(org_id)}::uuid;
  v_veh uuid;
  v_lunes date[];
  v_n int;
  v_precio numeric;
  v_total numeric;
begin
  perform set_config('request.jwt.claims', {q(json.dumps({"sub": aux_id, "role": "authenticated"}))}, true);
  select id into v_veh from app.vehiculo where org_id = v_org and codigo = {q(op['vehiculo_codigo'])};
  select coalesce(array_agg(lunes order by lunes), '{{}}') into v_lunes
  from (select lunes from public.semanas_vehiculo(v_veh) order by lunes desc limit {semanas}) x;
  v_n := cardinality(v_lunes);
  select t.precio into v_precio from app.tarifa t join app.concepto k on k.org_id = t.org_id and k.id = t.concepto_id
  where t.org_id = v_org and k.uso = 'hoja' and t.vigente_desde <= app.hoy(v_org)
  order by t.vigente_desde desc limit 1;
  v_total := v_precio * v_n + coalesce({ahorro_sql}, 0);
  perform public.cobrar_hojas({q(clave)}::uuid, v_veh, v_lunes, {ahorro_sql}, v_total,
    (select count(*)::int from unnest(v_lunes) l where l < date_trunc('week', app.hoy(v_org))));
end $$;
""")
    else:
        concepto_cod = clean(op, "concepto")
        linea = {"concepto": concepto_cod, "cantidad": float(clean(op, "cantidad") or "1")}
        if concepto_cod in importe_libre:
            linea["importe"] = float(clean(op, "importe"))
        if concepto_cod in materiales:
            linea["costo_unitario"] = 0
        payload = {
            "idempotency_key": op_id,
            "sentido": clean(op, "sentido"),
            "caja": clean(op, "caja"),
            "lineas": [linea],
        }
        # El registro de operaciones es interno: se invoca como la función del sistema, con el contexto de un usuario ADM.
        lines.append(claims(adm_id))
        person_sql = "null"
        if clean(op, "persona_codigo"):
            person_sql = f"(select id::text from app.persona where org_id = {q(org_id)}::uuid and codigo = {q(clean(op, 'persona_codigo'))})"
        veh_sql = "null"
        if clean(op, "vehiculo_codigo"):
            veh_sql = f"(select id::text from app.vehiculo where org_id = {q(org_id)}::uuid and codigo = {q(clean(op, 'vehiculo_codigo'))})"
        line_json = json.dumps(payload, ensure_ascii=False)
        # Se completa persona/vehículo con SQL para resolver los códigos a uuid dentro de la base.
        lines.append(f"""
do $$
declare
  v_datos jsonb := {q(line_json)}::jsonb;
begin
  if {q(clean(op, 'persona_codigo'))} <> '' then
    v_datos := jsonb_set(v_datos, '{{persona_id}}', to_jsonb({person_sql}));
  end if;
  if {q(clean(op, 'vehiculo_codigo'))} <> '' then
    v_datos := jsonb_set(v_datos, '{{vehiculo_id}}', to_jsonb({veh_sql}));
  end if;
  perform app.registrar_operacion(v_datos);
end $$;
""")

lines.append("commit;")
print("\n".join(lines))
PYEOF

psql "$DB" -v ON_ERROR_STOP=1 -q -f "$SQL_FILE"

echo "Resumen cargado en org demo ($ORG):"
psql "$DB" -v ON_ERROR_STOP=1 -c "
select 'usuarios' as entidad, count(*) as total from app.usuario_rol where org_id = '$ORG'
union all select 'cuentas', count(*) from app.cuenta where org_id = '$ORG'
union all select 'fondos', count(*) from app.centro_costo where org_id = '$ORG'
union all select 'cajas', count(*) from app.caja where org_id = '$ORG'
union all select 'conceptos', count(*) from app.concepto where org_id = '$ORG'
union all select 'tarifas', count(*) from app.tarifa where org_id = '$ORG'
union all select 'socios', count(*) from app.persona where org_id = '$ORG'
union all select 'vehiculos', count(*) from app.vehiculo where org_id = '$ORG'
union all select 'operaciones', count(*) from app.operacion where org_id = '$ORG'
order by entidad;
"

psql "$DB" -v ON_ERROR_STOP=1 -c "
select c.codigo as caja,
       coalesce(sum(case when o.sentido = 'entrada' then o.total else -o.total end), 0) as saldo
from app.caja c
left join app.operacion o on o.org_id = c.org_id and o.caja_id = c.id and o.revierte_a is null
where c.org_id = '$ORG'
group by c.codigo
order by c.codigo;
"

echo "Listo. Usuarios demo: la contraseña es Demo-demo-2026 (ver docs/entrega/demo/README.md)."
