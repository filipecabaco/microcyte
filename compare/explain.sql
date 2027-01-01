-- EXPLAIN where both are bound to do the same. Costs, and the choice between ways that a small table leaves open, are each one's own.
create table t (id int primary key, a int, name varchar(20), n numeric);
create table u (id int primary key, tid int, w text);
create table s (id int primary key, d date, who text default 'me', active bool default true, tags text[], j jsonb);
create table p (id int, k text, v int) partition by list (k);
create table p1 partition of p for values in ('a');
create table p2 partition of p for values in ('b');
insert into t select i, i % 5, 'n' || i, i from generate_series(1, 20) i;
insert into u select i, i, 'w' || i from generate_series(1, 10) i;
insert into s values (1, '2020-01-01', 'me', true, '{a,b}', '{"a":1}'), (2, '2021-01-01', 'x', false, '{}', '{}');
insert into p select i, case when i % 2 = 0 then 'a' else 'b' end, i from generate_series(1, 10) i;
analyze;
\set off 'costs off, timing off, summary off, buffers off'
explain (costs off) select * from t where a = 3 order by name limit 2;
explain (analyze, :off) select id from t where a = 3 and name = 'x';
explain (analyze, :off) select * from t where a > 2;
explain (analyze, :off) insert into t values (100, 1, 'x', 1), (101, 2, 'y', 2);
explain (costs off) insert into t values (200, 1, 'x', 1);
select count(*) from t;
explain (analyze, :off) delete from t where a = 2 and name = 'y';
select count(*) from t;
explain (costs off) select distinct a from t;
explain (costs off) select 1;
explain (costs off) select 1 where false;
explain (costs off) select * from generate_series(1, 3) g where g > 1;
explain (costs off) values (1), (2);
explain (costs off) select 1 union all select 2;
explain (costs off) select a, count(*) from t group by a having count(*) > 1;
explain (costs off, generic_plan, verbose) select id, a from t where a = $1 and name = $2;
explain (costs off, verbose) select lower(name) || 'x', a::text, case when a > 1 then 'x' end, name ~ 'a', a in (1, 2), name is null, n * 2.5, now(), -a from t;
explain (costs off) select * from s where not active or who like 'x%' or d between '2020-01-01' and '2020-02-01';
explain (costs off) select who, d from s order by lower(who) desc, 2;
explain (costs off) insert into s values (1) on conflict (id) do update set who = excluded.who where s.active;
explain (costs off) insert into s values (1) on conflict do nothing;
explain (costs off) select * from s for update;
explain (costs off) select unnest(tags) from s;
explain (costs off) select * from unnest(array[1, 2]) with ordinality u(a, b);
explain (costs off) select distinct on (who) who, id from s order by who, id desc;
explain (costs off) select * from s a full join s b using (id);
explain (costs off) select * from p where v = 3;
explain (costs off, format json) select * from t where a = 3 order by name desc limit 2;
explain (costs off, format yaml) select * from t where a = 3 order by name desc limit 2;
explain (costs off, format xml) select * from t where a < 3 order by name desc limit 2;
explain (analyze, :off, format json) select id from t where a = 3;
explain (analyze, :off, format json) insert into t select 300;
explain (costs off, format json) select 1 \gdesc
explain select 1 \gdesc
-- what is said about options
explain (nope) select 1;
explain (format foo) select 1;
explain (analyze maybe) select 1;
explain (timing) select 1;
explain (generic_plan, analyze) select 1;
explain (wal) select 1;
explain (serialize) select 1;
explain (serialize foo, analyze) select 1;
explain (costs 0) select 1;
explain (costs off, verbose true, verbose false) select 1;
explain verbose analyze select 1;
explain explain select 1;
explain select nope_at_all from t;
explain select $1;
explain ();
explain analyze on select 1;
-- other statements with a query in them
explain (costs off) create table zz as select * from t;
explain (analyze, :off) create table zz as select * from t;
select count(*) from zz;
prepare pp(int) as select * from t where a = $1;
explain (costs off) execute pp(3);
explain (costs off) execute nopp(3);
begin read only; explain (costs off) insert into t values (1); explain analyze insert into t values (1); rollback;
explain (costs off) declare c cursor for select 1;
explain (costs off) create materialized view mv as select 1;
-- nothing changes unless it runs
create function exf() returns int language sql volatile as 'insert into s (id) values (55) returning id';
explain (costs off) select exf();
select count(*) from s where id = 55;
explain (analyze, :off) select exf();
select count(*) from s where id = 55;
explain (costs off) with n as (delete from s where active returning id) select * from n;
select count(*) from s;
-- in a routine
do $$ declare r record; begin for r in explain (costs off) select 1 loop raise notice '%', r; end loop; end $$;
do $$ declare r text; begin execute 'explain (costs off) select 1' into r; raise notice '%', r; end $$;
create function ex1(text) returns setof text language plpgsql as $$ declare l text; begin for l in execute 'explain (costs off) ' || $1 loop return next l; end loop; end $$;
select * from ex1('select * from p1 where v > 3');
create function ex2() returns setof text language plpgsql as $$ begin return query explain (costs off) select 1; end $$;
select * from ex2();
create function ex3() returns setof text language plpgsql stable as $$ begin return query explain (costs off) select 1; end $$;
select * from ex3();
create function ex4() returns text language plpgsql as $$ declare r text; begin execute 'explain (costs off) select * from t' into r; return r; end $$;
select ex4();
create function ex5() returns text language plpgsql as $$ declare r text; begin begin execute 'explain select nope'; exception when others then return sqlerrm; end; return 'x'; end $$;
select ex5(), count(*) from t;
explain (analyze, costs off, timing off, summary off, buffers off) with n as (insert into t select 901, 'x' returning id) select count(*) from n;
-- The same rights are needed.
create role exno;
set role exno;
explain select * from t;
explain insert into t values (1);
explain delete from t;
reset role;
drop role exno;
-- With parameters.
prepare ep(int) as select * from u where tid = $1;
explain (costs off) execute ep(3);
explain (costs off, generic_plan) select * from u where tid = $1;
select 1 \bind \g
explain (costs off) select * from u where tid = $1 \bind 4 \g
select null::unknown, 'a'::unknown, pg_typeof('a'::unknown);
explain (costs off) select null::unknown;
create table un (a unknown);
select 3::unknown;
select '5'::unknown::int + 1;
create function unf(a unknown) returns int language sql as 'select 1';
create function unf() returns unknown language sql as 'select 1';
create function unf(a unknown) returns int language plpgsql as 'begin return 1; end';
create function unf() returns unknown language plpgsql as 'begin return 1; end';
explain (costs off) select null, 'a', 1;
select null, 'a' union select 'b', null order by 1;
create table unn as select null as a, 'x' as b;
\d unn
create view unv as select null as a, 'x' as b;
\d unv
-- Without these Postgres reads a table of three rows from its start to its end.
set enable_seqscan = off;
set enable_bitmapscan = off;
prepare kp(int, text) as select * from s p0 where p0.id > $1 and who = $2 limit $1;
set plan_cache_mode = force_generic_plan;
explain (verbose, costs off) execute kp(1, 'x');
explain (verbose, costs off) execute kp(null, null);
prepare kq(int) as select * from s p0 where p0.id > $1; explain (analyze, costs off, timing off, summary off, buffers off) execute kq(0);
execute kp(1, 'me');
set plan_cache_mode = force_custom_plan;
explain (verbose, costs off) execute kp(1, 'x');
