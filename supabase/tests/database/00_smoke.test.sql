begin;
select plan(1);
select ok(true, 'pgTAP funciona');
select * from finish();
rollback;
