-- Functions called with the names of their arguments, and the binary form of values.
\set VERBOSITY verbose
create schema nv; set search_path=nv;
create type nv.r as (a int, b text);
create function f1(w jsonb, m int = 3) returns setof nv.r language sql as $$ select g, w::text from generate_series(1,m) g $$;
create function f2(s name, m int, variadic o text[]) returns table(x int, y text) language plpgsql as $$ begin return query select m, u from unnest(o) u; end $$;
create function f3(p name, m int) returns setof nv.r language sql as $$ with q as (select '{"a":1}'::text d), z as (select '5'::text k) select t.a, t.b from q, z, nv.f1(w := q.d::jsonb, m := m) t(a,b) where t.a > 1 $$;
select * from f3('a', 3);
select * from f1(w := '{}', m := 2) t(c,d);
select * from f1(m := 2, w := '{}');
select * from f2('s', 2, 'a','b', null);
select x.* from (values ('k')) v(k), f2('s', 2, 'a', v.k, 'c') x;
select x.* from (values ('k')) v(k), f2('s', 2, variadic array['a', v.k]) x;
select f2('s', 2, 'a');
create function f4(variadic o int[]) returns int language sql as $$ select o[1] $$; select f4(1,2), f4(variadic array[4]), f4('7','8');
select int8send(5), int4send(-1), int2send(2::int2), textsend('ab'), boolsend(true), uuid_send('11111111-2222-3333-4444-555555555555'), float8send(1.5), numeric_send(1.5), date_send('2024-01-02'), timestamptz_send('2024-01-02 03:04:05+00'), jsonb_send('{"a":1}'), byteasend('\x01'), oidsend(7), float4send(1.5), timestamp_send('2024-01-02'), interval_send('1 day'), time_send('01:02'), json_send('[1]'), varcharsend('q'), name_send('n') is null;
select array_send('{1,2}'::int[]), record_send(row(1,'a'));
drop schema nv cascade;
