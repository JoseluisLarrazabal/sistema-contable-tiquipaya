-- La base real no da permisos sola a las funciones nuevas de public; la local, sí. Con esto las pruebas corren como la real:
-- a una función sin su grant le falla la prueba, y no recién a quien la usa.
alter default privileges for role postgres in schema public revoke execute on functions from public, anon, authenticated, service_role;
