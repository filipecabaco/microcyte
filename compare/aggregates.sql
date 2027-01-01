-- Aggregates that a database defines.
create table t (g text, n int, f float8, s text, b bool);
insert into t values ('a', 1, 1.5, 'x', true), ('a', 2, 2.5, 'y', false), ('b', 3, null, 'z', null), ('b', null, 4, null, true);
create aggregate mysum(int) (sfunc = int4pl, stype = int, initcond = '0');
create aggregate mysum(int) (sfunc = int4pl, stype = int, initcond = '0');
create or replace aggregate mysum(int) (sfunc = int4pl, stype = int, initcond = '10');
select mysum(n) from t; select g, mysum(n), sum(n) from t group by g order by g; select mysum(n) from t where false;
create aggregate nosum(int) (sfunc = int4pl, stype = int);
select nosum(n) from t; select nosum(n) from t where false; select nosum(n) filter (where n > 1), nosum(distinct n) from t;
create function join_step(st text, x text) returns text language sql as $$ select st || ',' || x $$;
create function join_strict(st text, x text) returns text language sql strict as $$ select st || ',' || x $$;
create function join_final(st text) returns text language plpgsql as $$ begin return '<' || coalesce(st, 'none') || '>'; end $$;
create aggregate joined(text) (sfunc = join_step, stype = text, finalfunc = join_final, initcond = '');
create aggregate joined2(text) (sfunc = join_strict, stype = text, finalfunc = join_final);
select joined(s), joined2(s) from t; select joined(s order by s desc), joined2(s order by n desc) from t; select joined(s), joined2(s) from t where false;
select g, joined2(s) from t group by g having joined2(s) <> '<z>' order by joined2(s);
select g, n, mysum(n) over (partition by g order by n), joined2(s) over (order by g, n rows between 1 preceding and current row) from t order by g, n;
create aggregate arr(anyelement) (sfunc = array_append, stype = anyarray, initcond = '{}');
select arr(n), arr(s) from t; select pg_typeof(arr(n)), pg_typeof(arr(s)) from t;
create aggregate avg2(float8) (sfunc = float8_accum, stype = float8[], finalfunc = float8_avg, initcond = '{0,0,0}'); select avg2(f) from t;
create aggregate mul(float8) (sfunc = float8mul, stype = float8, initcond = 1); select mul(f) from t;
create aggregate jm(jsonb) (sfunc = jsonb_concat, stype = jsonb, initcond = '{}'); select jm(jsonb_build_object(g, n) order by n) from t;
create aggregate lastv(anyelement) (sfunc = lastf, stype = anyelement);
create function lastf(anyelement, anyelement) returns anyelement language sql immutable strict as 'select $2';
create aggregate lastv(anyelement) (sfunc = lastf, stype = anyelement); select lastv(n), lastv(s order by s) from t;
create aggregate two(int, int) (sfunc = twof, stype = int, initcond = '0');
create function twof(int, int, int) returns int language sql as 'select $1 + $2 * $3';
create aggregate two(int, int) (sfunc = twof, stype = int, initcond = '0'); select two(n, 2) from t;
create aggregate cnt(*) (sfunc = int8inc, stype = int8, initcond = '0'); select cnt(*) from t; select cnt(n) from t;
create aggregate bad1(int) (stype = int); create aggregate bad1(int) (sfunc = int4pl); create aggregate bad1(int) (sfunc = nofn, stype = int); create aggregate bad1(int) (sfunc = int4pl, stype = text); create aggregate bad1(int) (sfunc = int4pl, stype = int, foo = 1);
create aggregate bad1(int) (sfunc = int4pl, stype = int, initcond = 'x'); create aggregate bad1(int) (sfunc = join_final, stype = int); create aggregate bad1(text) (sfunc = join_step, stype = text, finalfunc = nofn);
create aggregate bad2(text) (sfunc = join_strict, stype = int);
create aggregate old_way (basetype = int, sfunc = int4pl, stype = int, initcond = 0); select old_way(n) from t;
create aggregate mx(int) (sfunc = int4larger, stype = int, sortop = >); select mx(n) from t;
create aggregate par(int) (sfunc = int4pl, stype = int, combinefunc = int4pl, parallel = safe, initcond = '0'); select par(n) from t;
create aggregate pct(float8 order by float8) (sfunc = float8pl, stype = float8);
create aggregate mov(int) (sfunc = int4pl, stype = int, msfunc = int4pl, minvfunc = int4mi, mstype = int);
create aggregate ba(bool) (sfunc = booland_statefunc, stype = bool); select ba(b) from t;
\da
\df
\da+ mysum
select proname, prokind, proisstrict, prosrc, provolatile, proparallel from pg_proc where proname in ('mysum', 'par') order by 1;
select aggfnoid::regproc, aggkind, aggtransfn, aggfinalfn, aggtranstype::regtype, agginitval from pg_aggregate where aggfnoid in ('mysum'::regproc, 'joined'::regproc) order by 1;
select mysum(n, 1) from t; select mysum('x'); select mysum(n) from t where mysum(n) > 1; select mysum(mysum(n)) from t; select mysum(distinct n order by n) from t; select mysum(g) from t;
create view v as select g, mysum(n) as m from t group by g; select * from v order by g; \d+ v
drop aggregate mysum(int); drop function mysum(int); drop aggregate mysum(int) cascade; select * from v;
drop function join_step(text, text); drop aggregate nope(int); drop aggregate if exists nope(int); drop aggregate if exists nope(*); drop aggregate join_final(text);
alter aggregate nosum(int) rename to nosum2; select nosum2(n) from t; alter aggregate nosum2(int) owner to me; create schema sc; alter aggregate nosum2(int) set schema sc; select sc.nosum2(n) from t; select nosum2(n) from t;
comment on aggregate joined(text) is 'x'; \da joined
drop aggregate joined(text), joined2(text); create function mul(float8) returns int language sql as 'select 1'; create or replace function mul(float8) returns float8 language sql as 'select 1.0::float8'; create or replace aggregate join_final(text) (sfunc = join_strict, stype = text);
grant execute on function mul(float8) to public; select pg_get_functiondef('mul(float8)'::regprocedure); alter function mul(float8) strict; call mul(1);
drop function join_strict(text, text) cascade; drop schema sc cascade;
create aggregate arr2(anycompatible) (sfunc = array_append, stype = anycompatiblearray, initcond = '{}');
select arr2(n order by n desc nulls last), arr2(s) from t; select g, arr2(distinct b) from t group by g order by g;
create aggregate arr3(anycompatiblearray) (sfunc = array_cat, stype = anycompatiblearray); select arr3(array[n, n]) from t where n > 1;
create table prod (k int, v numeric); insert into prod values (1, 1.5), (1, 2), (2, 4), (2, null);
create aggregate product(numeric) (sfunc = numeric_mul, stype = numeric);
select k, product(v), product(v) + 1, count(*) from prod group by k order by k; select product(v) filter (where k = 1) from prod having product(v) > 1;
select k from prod group by k having product(v) = 4; select (select product(v) from prod p where p.k = q.k) from prod q group by k order by k;
select product(v) over (order by v rows unbounded preceding), product(v) over () from prod order by v;
select k from prod order by product(v); select product(v) from prod group by 1;
create table uses (a int default mul(1)); create index on prod (product(v)); select product(v) into made from prod; select * from made;
revoke execute on function product(numeric) from public; create role agg_tester; grant select on prod to agg_tester; set role agg_tester; select product(v) from prod; reset role; grant execute on function product(numeric) to agg_tester; set role agg_tester; select product(v) from prod; drop aggregate product(numeric); reset role;
drop owned by agg_tester; drop role agg_tester;
drop aggregate product(numeric);
select product(v) from prod;
