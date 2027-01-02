-- What the catalog tells about functions, types and casts that every database has, as drivers and ORMs ask for it,
-- and which function is meant when somebody makes one with the name of one of those.
select array['character varying'::regtype, 'int4'::regtype]::oidvector::text, array[1,2]::int2vector, '1 2'::oidvector;
select array[1,2]::oid[]::oidvector;
select '{1,2}'::int2[]::int2vector;
select '1 2'::oidvector::oid[], '1 2'::int2vector::int2[], '1 2'::oidvector::regtype[], ('1 2'::int2vector::int[])[0];
select array[['int4'::regtype]]::oidvector;
SELECT exists(SELECT * FROM pg_proc WHERE proname='lower' AND proargtypes = ARRAY['character varying'::regtype]::oidvector) OR exists(SELECT * FROM pg_proc INNER JOIN pg_cast ON ARRAY[casttarget]::oidvector = proargtypes WHERE proname='lower' AND castsource = 'character varying'::regtype);
select typname, typinput, typoutput, typreceive, typsend from pg_type where typname in ('xml', 'money', 'anyelement', 'timetz', 'polygon', 'refcursor', 'inet', 'pg_snapshot', 'text', 'uuid', 'trigger', 'txid_snapshot') order by 1;
select typname from pg_type t where t.typinput::regproc::text <> 'array_in' and typname in ('xml', '_xml', 'inet') order by 1;
select to_regproc('now'), to_regprocedure('now()'), 871::regproc, 871::regprocedure, 1299::regproc, 3058::regprocedure, to_regproc('lower'), to_regprocedure('md5(text)');
select oid, pg_get_function_result(oid), pg_get_function_arguments(oid), pg_get_function_identity_arguments(oid), pg_function_is_visible(oid) from pg_proc where oid in (871, 3058, 2331, 2335) order by 1;
select has_function_privilege('me', 'lower(text)', 'execute'), has_function_privilege('now()', 'execute');
select p.proname, l.lanname, prokind, provolatile, proisstrict, proretset, proargtypes, prorettype::regtype, prosrc, proacl, pronargs, provariadic::regtype from pg_proc p join pg_language l on l.oid = prolang where proname in ('lower', 'md5', 'concat', 'row_number', 'now') and 4537 <> all (proargtypes::oid[]) order by proname, p.oid;
select castsource::regtype, casttarget::regtype, castcontext, castmethod, castfunc from pg_cast where castsource = 'varchar'::regtype and casttarget in ('text'::regtype, 'name'::regtype) order by 2::text;
select spcname, spcacl, spcoptions, pg_tablespace_location(oid) from pg_tablespace order by 1;
select pg_tablespace_location(5);
\df md5
\df pg_catalog.now
-- Which one is meant.
create function lower(a int) returns text language sql as 'select ''int''';
select lower('X'), lower(3), lower('Y'::text), lower('Z'::varchar), 'lower(int)'::regprocedure;
select 'lower'::regproc;
drop function lower(int);
create function length(a text) returns int language sql as 'select -1';
create function length(a int) returns int language sql as 'select a';
select length('abc'), length(7), length('x'::varchar), public.length('abc');
create function plp() returns int language plpgsql as 'begin return length(''ab''); end';
select plp();
set search_path to public, pg_catalog;
select length('abc');
reset search_path;
drop function plp(), public.length(text), length(int);
create aggregate max(int) (sfunc = int4pl, stype = int);
select max(x), public.max(x) from generate_series(1, 3) x;
drop aggregate public.max(int);
create schema s1;
set search_path to s1, pg_catalog, public;
select current_schemas(true), current_schemas(false), current_schema;
create table st (a int);
select 'st'::regclass, to_regclass('pg_class');
reset search_path;
drop schema s1 cascade;
-- What checks, indexes and defaults show of the table that they are over.
create table ex (id serial, a int default (1+2), b varchar(20) check (b <> 'x'), g int generated always as (ex.a * 2) stored, unique (b), constraint n check (ex.a > 0 or ex.b is null));
create index ex1 on ex ((ex.a + 1), lower(ex.b)) where ex.a > 2 and ex.b = 'q';
create unique index ex2 on ex (lower(ex.b), (a + 1));
select pg_get_expr(adbin, adrelid), pg_get_expr(adbin, adrelid, true) from pg_attrdef where adrelid = 'ex'::regclass order by adnum;
select pg_get_expr(conbin, conrelid), pg_get_expr(conbin, conrelid, true), pg_get_constraintdef(oid) from pg_constraint where conrelid = 'ex'::regclass order by conname;
select pg_get_expr(indpred, indrelid), pg_get_expr(indpred, indrelid, true), pg_get_expr(indexprs, indrelid), pg_get_indexdef(indexrelid), pg_get_indexdef(indexrelid, 1, true) from pg_index where indexrelid = 'ex1'::regclass;
insert into ex (b) values ('ab');
insert into ex (b) values ('AB');
alter table ex rename to ex3;
alter table ex3 rename column b to "B c";
insert into ex3 ("B c") values ('aB');
drop table ex3;
-- Numbers that were taken stay taken, whatever became of the row and the connection.
create table sq (id serial primary key, e text unique);
insert into sq (e) values ('a');
insert into sq (e) values ('a');
\c
select last_value from sq_id_seq;
begin;
select nextval('sq_id_seq');
rollback;
\c
insert into sq (e) values ('b') returning id;
\c
select last_value, is_called from sq_id_seq;
drop table sq;
-- What a part of something is called.
select (array[1,2])[1], (string_to_array('a,b', ','))[1], ('{1,2}'::int[])[1], ('{1,2}'::int[])[1:1], ('{"a":1}'::jsonb)['a'], (array[1,2])[1]::text, (array[1,2])[1] + 1, (select array[4])[1];
select (x.a)[1], x.a[1] from (select array[3] a) x;
