-- Casts that a database defines itself.
create type cx as (r float8, i float8);
create type mood as enum ('sad', 'ok');
create function int_cx(int) returns cx language sql immutable as $$ select row($1, 0)::cx $$;
create function cx_txt(cx) returns text language sql immutable as $$ select 'cx:' || $1.r $$;
create function bool_text(bool) returns text language sql immutable as $$ select 'b' $$;
select 5::cx; select cast(5 as cx);
create cast (int as cx) with function int_cx(int); select 5::cx, cast(5 as cx), (2 + 3)::cx;
create cast (int as cx) with function int_cx(int);
create table t (c cx, m mood, s text, j jsonb); insert into t (c) values (5); insert into t (c) values (5::cx); select * from t;
drop cast (int as cx); create cast (int as cx) with function int_cx(int) as assignment; insert into t (c) values (6); update t set c = 7 where (c).r = 6; select c from t; 
create function takes(cx) returns float8 language sql as 'select $1.r'; select takes(5);
drop cast (int as cx); create cast (int as cx) with function int_cx(int) as implicit; select takes(5); select takes(5::smallint);
create cast (varchar as mood) with inout as implicit; select 'ok'::varchar::mood; insert into t (m) values ('ok'::varchar); select m from t where m = 'ok'::varchar;
create cast (text as mood) with inout as assignment; insert into t (m) values (lower('SAD')); select count(*) from t where m = 'sad';
create cast (mood as int) with inout; select 'ok'::mood::int;
create cast (cx as text) with function cx_txt(cx) as implicit; select 5::cx::text; select '(1,2)'::cx || 'x'; select length('(1,2)'::cx);
create cast (int as mood) without function; create cast (int as bool) with inout; create cast (text as int) with inout; create cast (int as int) with inout; create cast (nope as int) with inout; create cast (int as cx) with function nofn(int); create cast (bool as cx) with function int_cx(int); create cast (int as text) with function int_cx(int);
create domain posint as int check (value > 0); create cast (text as posint) with inout; create cast (int as mood) with function int_cx(int);
create cast (bigint as cx) with function int_cx(int); 
\dC mood
\dC+ cx
select castsource::regtype, casttarget::regtype, castfunc::regproc, castcontext, castmethod from pg_cast where casttarget in ('cx'::regtype, 'mood'::regtype) or castsource in ('cx'::regtype, 'mood'::regtype) order by 1, 2;
create view v as select 5::cx as a, cast(m as int) as b from t where false; select * from v; \d+ v
drop function int_cx(int); drop cast (int as cx); drop cast (int as cx) cascade; drop cast (int as cx); drop cast if exists (int as cx); drop cast (int as nope); drop cast if exists (int as nope); drop cast (int as int8);
comment on cast (cx as text) is 'x'; comment on cast (int as cx) is 'y'; \dC+ cx
drop type mood cascade; drop function cx_txt(cx) cascade; select '(1,2)'::cx::text;
create cast (jsonb as cx) with inout; drop type cx; drop type cx cascade; select count(*) from pg_cast where oid > 16384;
create type p as (x int, y int); create function p_of(int, int, bool) returns p language sql immutable as 'select row($1, $2)::p'; create cast (int as p) with function p_of(int, int, bool) as assignment; select 4::p; create table q (v p); insert into q values (9); select * from q;
create function p_x(p) returns int language sql immutable as 'select $1.x'; create cast (p as int) with function p_x(p) as implicit; select v::int + 1, abs(v), v + 1 from q; select sum(v::int) from q; insert into q select 3; select array_agg(v::int order by v::int) from q;
alter table q add n int default 3::p::int; alter table q alter v type int; select * from q; alter table q alter v type p; select * from q;
create cast (int as mood2) with inout; create cast (p as p) with inout; create cast (p as int) with inout; create cast (anyelement as p) with inout; create cast (p as float8) without function; create cast (bigint as p) with function p_x(p); create cast (p as text) with function p_of(int, int, bool);
do $$ declare a p; b int; begin a := 7; b := a; raise notice '% %', a, b; end $$; create function g() returns p language sql as 'select 8'; select g();
create role caster; set role caster; create cast (p as numeric) with inout; drop cast (p as int); reset role; drop role caster;
drop function p_x(p); drop function p_x(p) cascade; select v::int from q; drop table q; drop type p cascade; select count(*) from pg_cast where castsource > 16384;
