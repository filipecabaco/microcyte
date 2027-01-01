-- SQL functions
create table p(id serial primary key, name text, n int default 0);
insert into p(name, n) values ('a', 1), ('b', 2), ('c', 3);
create function add(a int, b int) returns int language sql as 'select a + b';
select add(1, 2), add(b => 5, a => 1);
create function addd(int, int) returns int language sql immutable strict as $$ select $1 + $2 $$;
select addd(1, null), addd(3, 4);
create or replace function add(a int, b int) returns int language sql as 'select a + b + 1';
select add(1, 2);
create or replace function add(a int, b int) returns text language sql as 'select 1';
create function add(a int, b int) returns int language sql as 'select 1';
create function names() returns setof text language sql stable as 'select name from p order by id';
select * from names();
select names();
create function rowsof(min int) returns setof p language sql as 'select * from p where n >= min order by id';
select * from rowsof(2);
select name from rowsof(2) as r where r.n = 3;
create function tab(k int) returns table(x int, y text) language sql as 'select n, name from p where n > k order by 1';
select * from tab(1);
select tab(1);
create function outs(in a int, out b int, out c text) language sql as $$ select a * 2, 'v' || a $$;
select * from outs(4);
select outs(4);
select (outs(4)).c;
create function dflt(a int, b int default 10) returns int language sql return a * b;
select dflt(2), dflt(2, 3), dflt(b => 4, a => 5);
create function vari(variadic a int[]) returns bigint language sql as 'select count(*) from unnest(a)';
select vari(1,2,3), vari(variadic array[1,2]);
create function over_(a int) returns text language sql as $$ select 'int' $$;
create function over_(a text) returns text language sql as $$ select 'text' $$;
select over_(1), over_('x'), over_('x'::text);
drop function over_;
drop function over_(int);
drop function over_;
drop function over_;
drop function if exists over_;
create function ins(t text) returns int language sql as 'insert into p(name) values (t) returning id';
select ins('new');
select id, name, n from p order by id;
create function bad1() returns int language sql as 'select nope from p';
create function bad2() returns int language sql as 'select ''x''::text';
create function bad3() returns int language nope as 'x';
select nofunc(1);
select add('x', 1);
select add(1);
-- PL/pgSQL
create function pl1(a int) returns int language plpgsql as $$
declare
  b int := 2;
  c constant int := 3;
begin
  b := b + a;
  return b * c;
end $$;
select pl1(1), pl1(null);
create function fact(n int) returns bigint language plpgsql as $$
begin
  if n <= 1 then return 1; end if;
  return n * fact(n - 1);
end $$;
select fact(10);
create function loops(n int) returns text language plpgsql as $$
declare s text := ''; i int := 0; r record; x int;
begin
  for i in 1..n loop s := s || i; continue when i = 2; exit when i = 4; s := s || ','; end loop;
  for i in reverse 3..1 loop s := s || i; end loop;
  for i in 1..10 by 4 loop s := s || '|' || i; end loop;
  while i < 3 loop i := i + 1; s := s || 'w'; end loop;
  loop i := i + 1; if i > 5 then exit; end if; end loop;
  for r in select * from p order by id loop s := s || r.name || r.n; end loop;
  foreach x in array array[7,8] loop s := s || '<' || x || '>'; end loop;
  return s || i;
end $$;
select loops(6);
create function cases(a int) returns text language plpgsql as $$
begin
  case a when 1, 2 then return 'low'; when 3 then return 'three'; else return 'high'; end case;
end $$;
select cases(1), cases(3), cases(9);
create function cases2(a int) returns text language plpgsql as $$
begin
  case when a > 5 then return 'big'; when a < 0 then return 'neg'; end case;
end $$;
select cases2(6);
select cases2(3);
create function sets(k int) returns setof int language plpgsql as $$
begin
  for i in 1..k loop return next i * 10; end loop;
  return query select n from p where n > 0 order by n;
  return;
end $$;
select * from sets(2);
create function tabl(k int) returns table(a int, b text) language plpgsql as $$
begin
  a := k; b := 'first'; return next;
  return query select p.n, p.name from p where p.n = k;
end $$;
select * from tabl(2);
create function into_(k int) returns text language plpgsql as $$
declare v text; r p%rowtype; m p.n%type;
begin
  select name into v from p where id = k;
  if not found then return 'none'; end if;
  select * into r from p where id = k;
  select n into strict m from p where id = k;
  return v || r.n || m;
end $$;
select into_(1), into_(99);
create function strict_(k int) returns text language plpgsql as $$
declare v text;
begin
  select name into strict v from p where id >= k;
  return v;
end $$;
select strict_(99);
select strict_(1);
create function catches(a int) returns text language plpgsql as $$
declare d text; m text; st text;
begin
  begin
    insert into p(name) values ('lost');
    if a = 0 then perform 1 / a; elsif a = 1 then raise exception 'own %', a using errcode = 'P0099', detail = 'dd', hint = 'hh'; elsif a = 2 then insert into p(id) values (1); end if;
    return 'fine';
  exception
    when division_by_zero then return 'div ' || sqlerrm;
    when unique_violation then get stacked diagnostics m = message_text, d = pg_exception_detail, st = returned_sqlstate; return m || d || st;
    when others then return sqlstate || ' ' || sqlerrm;
  end;
end $$;
select catches(0);
select catches(1);
select catches(2);
select count(*) from p where name = 'lost';
select catches(3);
select count(*) from p where name = 'lost';
create function dyn(t text, k int) returns bigint language plpgsql as $$
declare c bigint;
begin
  execute format('select count(*) from %I where n >= $1', t) into c using k;
  return c;
end $$;
select dyn('p', 2);
select dyn('nope', 2);
create function diag() returns int language plpgsql as $$
declare k int;
begin
  update p set n = n + 1 where n > 0;
  get diagnostics k = row_count;
  return k;
end $$;
select diag();
do $$ begin raise notice 'hello % and %', 1, 'two'; raise warning 'warn'; raise info 'info'; raise debug 'no'; end $$;
do $$ begin raise exception 'stop'; end $$;
do $$ begin raise exception using message = 'm', errcode = '22012'; end $$;
do $$ begin raise division_by_zero; end $$;
do $$ declare x int; begin x := 'abc'; end $$;
do $$ begin assert 1 = 2, 'no good'; end $$;
do $$ begin perform nope(); end $$;
do $$ begin x := 1; end $$;
do $$ begin if true then end $$;
create function noreturn() returns int language plpgsql as $$ begin null; end $$;
select noreturn();
create function polyf(a anyelement) returns anyelement language plpgsql as $$ begin return a; end $$;
select polyf(1), polyf('x'::text);
-- procedures
create procedure pr(a int, inout b int) language plpgsql as $$ begin b := a + b; insert into p(name) values ('pr'); end $$;
call pr(1, 2);
create procedure pr2(t text) language sql as 'insert into p(name) values (t)';
call pr2('two');
select name from p where name in ('pr', 'two') order by id;
select pr2('x');
call add(1, 2);
drop procedure pr;
drop function pr2;
drop procedure pr2(text);
-- triggers
create table t(id int primary key, v int, note text, at timestamptz);
create table log(id serial, what text);
create function tf() returns trigger language plpgsql as $$
begin
  insert into log(what) values (tg_name || ' ' || tg_when || ' ' || tg_op || ' ' || tg_level || ' ' || tg_table_name || ' ' || tg_nargs || coalesce(tg_argv[0], '-'));
  if tg_op = 'DELETE' then return old; end if;
  return new;
end $$;
create trigger a_before before insert or update or delete on t for each row execute function tf('x');
create trigger b_after after insert or update or delete on t for each row execute function tf();
create trigger c_stmt before insert or update or delete on t execute function tf();
create trigger d_stmt after insert or update or delete on t for each statement execute function tf();
insert into t values (1, 1), (2, 2);
update t set v = v + 1 where id = 1;
delete from t where id = 2;
select what from log order by id;
truncate log;
create function setit() returns trigger language plpgsql as $$ begin new.note := 'set ' || new.v; if new.v = 13 then return null; end if; new.v = new.v * 2; return new; end $$;
create trigger e_set before insert or update of v on t for each row when (new.v > 5) execute function setit();
insert into t values (3, 3), (4, 10), (5, 13) returning *;
update t set v = 7 where id = 3 returning *;
update t set note = 'n' where id = 3 returning *;
select id, v, note from t order by id;
insert into t values (1, 9) on conflict (id) do update set v = excluded.v returning *;
create trigger e_set before insert on t for each row execute function setit();
create or replace trigger e_set before insert on t for each row execute function setit();
drop trigger e_set on t;
drop trigger e_set on t;
drop trigger if exists e_set on t;
alter trigger d_stmt on t rename to dd;
alter table t disable trigger a_before;
truncate log;
update t set v = 0 where id = 1;
select what from log order by what;
alter table t disable trigger all;
truncate log;
update t set v = 0 where id = 1;
select count(*) from log;
alter table t enable trigger all;
create function tt() returns trigger language plpgsql as $$ declare k int; begin select count(*) into k from newrows; insert into log(what) values ('trans ' || k); return null; end $$;
create trigger tr after insert on t referencing new table as newrows for each statement execute function tt();
truncate log;
insert into t values (20, 1), (21, 1), (22, 2);
select what from log where what like 'trans%';
create trigger bad before insert on t for each row execute function nofunc();
create trigger bad before insert on t for each row execute function pl1();
create trigger bad before insert on nope for each row execute function tf();
create trigger bad before insert on t for each row when (old.v = 1) execute function tf();
create trigger bad before insert on t when (new.v = 1) execute function tf();
drop function tf();
create function audit() returns trigger language plpgsql as $$ begin raise exception 'no changes to %', tg_table_name using errcode = 'check_violation'; end $$;
create table ro(a int);
create trigger ro before insert on ro for each row execute function audit();
insert into ro values (1);
drop table ro;
create table parent(id int primary key);
create table child(id int, pid int references parent on delete cascade on update cascade);
create trigger ch after delete or update on child for each row execute function tf();
insert into parent values (1), (2);
insert into child values (10, 1), (11, 2);
truncate log;
delete from parent where id = 1;
update parent set id = 5 where id = 2;
select what from log order by id;
create function chk() returns trigger language plpgsql as $$ begin raise notice 'checked %', new.id; return null; end $$;
create constraint trigger late after insert on parent deferrable initially deferred for each row execute function chk();
begin;
insert into parent values (100);
select 'before commit';
commit;
drop function chk() cascade;
alter table t drop column v;
drop function tf() cascade;
drop function setit(), tt();
-- types in functions
create type mood as enum ('sad', 'ok');
create function m(x mood) returns text language sql as 'select x::text';
select m('ok');
drop type mood;
drop type mood cascade;
create function onp(r p) returns text language sql as 'select r.name';
select onp(p) from p order by id limit 2;
drop table p;
