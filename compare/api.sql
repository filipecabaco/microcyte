-- What a web API in front of a database asks of it: computed columns, types with casts of their own, rows as JSON.
create schema api;
set search_path = api;
create table items (id bigserial primary key, n int);
insert into items (n) values (10), (20), (30);
create table owners (id int primary key, name text, boss int);
insert into owners values (1, 'ann', null), (2, 'bob', 1), (3, null, 1);

-- A function of a row as if it were a column.
create function always_true(items) returns boolean language sql stable as $$ select true $$;
create function twice(items) returns int language sql as $$ select $1.n * 2 $$;
create function twice(owners) returns text language sql as $$ select $1.name || $1.name $$;
create function n(owners) returns int language sql as $$ select 7 $$;
create function bosses(owners) returns setof owners rows 1 language sql as $$ select * from owners where id = $1.boss $$;
select items.always_true, items.id from items order by id;
select items.twice from items where items.always_true = true order by items.twice desc;
select i.twice, i.n from items i where i.twice > 20 order by 1;
select twice from items;
select owners.twice, owners.n from owners order by id;
select items.count from items;
select i.max from items i;
select o.name, i.count from owners o, items i group by o.name order by 1;
select items.nope from items;
select nobody.twice from items;
select x.twice from (select * from items) x;
select x.twice from (select id, n from items) x;
select (i).twice from items i order by 1;
select (x).always_true from (select i as x from items i) y;
select o.bosses from owners o order by o.id;
select (o.bosses).name from owners o where o.id = 2;
create view item_view as select items.twice, items.id from items;
select * from item_view order by id;
select pg_get_viewdef('item_view'::regclass);
create function search_items(id bigint) returns setof items language sql stable as $$ select * from items where items.id = $1 $$;
select c.always_true, c.id from search_items(2) c;
select c.twice from search_items("id" := 2) c;
with s as (select items.* from items where items.twice = 40) select count(t), coalesce(json_agg(t), '[]') from (select * from s) t;
with s as (select c.always_true, c.id from search_items(1) c) select items.id, items.always_true from s as items;

-- What a function with one name to give calls its column.
create function one_out(a int, out b int) language sql as $$ select $1 + 1 $$;
create function one_inout(inout a int) language sql as $$ select $1 + 1 $$;
create function one_table() returns table(a text) language sql as $$ values ('A'), ('B') $$;
create function no_name() returns int language sql as $$ select 5 $$;
select * from one_out(1); select * from one_out(1) c; select c.* from one_out(1) c; select c.b, c from one_out(1) c;
select * from one_inout(1) c; select * from one_table() c; select c.a from one_table() c; select * from no_name() c; select * from no_name() c(d); select * from one_out(1) c(d);
select json_agg(t) from (select c.* from one_out(5) c) t;
select * from one_table() with ordinality c;
select one_out(3); select (one_out(3)); select c.c from one_out(1) c;

-- `VARIADIC` with a name.
create function joined(sep text, variadic v text[] default '{}') returns text language sql as $$ select array_to_string(v, sep) $$;
create function listed(variadic v text[] default '{}') returns text[] language sql as $$ select v $$;
select listed(variadic v := '{a,b}'::text[]), listed(variadic "v" := array['x']), listed(), listed('p', 'q');
select joined('-', variadic v := '{a,b}'::text[]), joined('-', 'a', 'b', 'c'), joined(sep := '+', variadic v := '{c,d}');
select listed(v := '{a,b}'::text[]);
select b.v, l.x from (select '{"v":["hi","there"]}'::json as j) p, lateral (select "v" from json_to_record(p.j) as _("v" text[]) limit 1) b, lateral (select listed(variadic "v" := b."v") x) l;

-- Domains over the same type each find their own function.
create domain color as int check (value >= 0);
create domain isodate as timestamp with time zone;
create domain unixtz as timestamp with time zone;
create domain "any/*" as bytea;
create domain "text/x.y" as text;
create function "json"(color) returns json language sql immutable as $$ select case when $1 is null then to_json(''::text) else to_json('#' || lpad(upper(to_hex($1)), 6, '0')) end $$;
create function "json"(isodate) returns json language sql immutable as $$ select to_json(replace(to_char($1 at time zone 'utc', 'YYYY-MM-DD"T"HH24:MI:SS'), '.000000', '') || 'Z') $$;
create function "json"(unixtz) returns json language sql immutable as $$ select to_json(extract(epoch from $1)::bigint) $$;
create table todos (id int primary key, label color default 0, due isodate, made unixtz);
insert into todos values (1, 0, '2018-01-02T00:00:00Z', '2017-12-14 01:02:30Z'), (2, 256, null, null);
select "json"(todos.label), "json"(todos.due), "json"(made) from todos order by id;
select "json"(due) as due, id, "json"(label) as label, "json"(due) as due from todos order by id;
with s as (select "json"(due) as due, id, "json"(due) as due from todos) select count(t), coalesce(json_agg(t), '[]') from (select * from s) t;
with s as (select "json"(due) as due, id, "json"(due) as due from todos) select count(t), coalesce(json_agg(t), '[]') from (select s.due from s) t;
select row_to_json(t) from (select 1 as a, 2 as a, 'x' as b) t;
select t from (select 1 as a, 2 as a) t;
select "json"('2018-01-01'::timestamptz);
-- A domain's name turns a value into it.
select "any/*"('\x01'::bytea), "text/x.y"('a'::text), color(5), pg_typeof("text/x.y"('a'::text)), pg_typeof(color(5));
select api."any/*"('a'), api."any/*"(b) from (select 'z'::bytea as b) t;
select color(-1);
select color('7'::text);
select api.nothing(1);

-- Whole rows.
select id from owners o where o is not null order by id;
select u.id from items u left join lateral (select * from owners o where o.id = u.id) x on true where x is distinct from null order by 1;
select u.id from items u left join lateral (select * from owners o where o.id = u.id and false) x on true where x is not distinct from null order by 1;
select u.id from items u left join lateral (select o.id, o.name from owners o where o.id = u.id and o.id < 2) x on true where x is distinct from null or u.id = $$3$$;
select u.id from items u left join lateral (select o.id, o.name from owners o where o.id = u.id and o.id < 2) x on true where x = null;
select count(x) from (select 1 as a, null as b union all select null, null) x;
select json_agg(x) from (select from owners) x;
select json_agg(x)::jsonb as x from (select from owners where false) x;
select count(*) from owners o left join lateral (select json_agg(y)::jsonb as y from (select from items i left join lateral (select from owners z where z.id = i.id) w on true where i.id = o.id) as y) as y on true;

-- JSON without nulls.
select json_strip_nulls('{"a":1, "b":null,"c":[1,null, {"d":null,"e":2}],"f":{"g":null}}');
select json_strip_nulls('[{"a": 1,  "b":"x\u0041"}, null, 1.50]'), json_strip_nulls(' null '), json_strip_nulls(null);
select jsonb_strip_nulls('{"a":1, "b":null,"c":[1,null, {"d":null,"e":2}],"f":{"g":null}}');
select json_strip_nulls(json_agg(o)) from owners o;
select json_strip_nulls('{"c":[1,null, {"d":null,"e":[null]}]}', true), jsonb_strip_nulls('{"c":[1,null, {"d":null,"e":[null]}]}', true);

-- Aggregates of whole rows.
create function rows_step(state text, next anyelement) returns text language sql as $$ select state || next::text || E'\n' $$;
create aggregate rows_text(anyelement) (sfunc = rows_step, stype = text, initcond = '');
create function owner_step(state text, next owners) returns text language sql as $$ select state || coalesce(next.name, '?') || ';' $$;
create aggregate owner_names(owners) (sfunc = owner_step, stype = text, initcond = '');
select rows_text(o) from owners o; select rows_text(t) from (select id, name from owners) t; select rows_text(t) from (select name as x from owners) t;
select owner_names(o) from owners o; select owner_names(t) from (select * from owners) t; select owner_names(t) from (select id, name from owners) t;
with s as (select owners.* from owners) select count(t), owner_names(t) from (select * from s) t;
with s as (select owners.* from owners) select count(t), rows_text(t) from (select * from s) t;
select rows_text(n) from items;

-- Text given where characters of a fixed number are taken.
create function fixed(a char(4), b char(4)[]) returns table(a char, b char[]) language sql as $$ select $1, $2 $$;
select * from fixed('abcdefg'::varchar, '{abc,abcdefg}'::varchar[]);
select * from fixed(a := 'abcdefg'::character varying, b := '{abc,abcdefg}'::character varying[]);
create function bits(a bit(4)) returns bit language sql as $$ select $1 $$;
select bits('101010');
select bits('1010'::varchar);

-- Ranges next to each other.
select numrange(1,5) &< numrange(2,6), numrange(1,5) &> numrange(2,6), int4range(1,3) &< '[0,3]', '[3,4)'::int4range &> int4range(1,3), 'empty'::int4range &< int4range(1,2), int4range(1,null) &< int4range(2,5), int4range(null,3) &> int4range(null,2);

-- A change that `WITH` holds, and one that reads it in another `WITH`.
with s as (insert into owners values (9, 'new', null) returning *) select count(t), case when count(t) = 1 then coalesce((with d as (select row_to_json(_) as r from s as _ limit 1) select array_agg(k.key || '=' || coalesce('eq.' || k.value, 'is.null')) from d cross join json_each_text(d.r) as k where k.key in ('id', 'boss')), array[]::text[]) else array[]::text[] end from (select * from s) t;
-- Functions that write, called from a query inside.
create function adds() returns int language plpgsql as $$ begin insert into items(n) values (99); return 1; end $$;
with s as (select c.v from (select adds() v) c) select json_agg(t.v) from (select x.* from s as x) t;
select count(*) from items;
create function says() returns setof items language sql as $$ select set_config('api.headers', '[{"a":"b"}]', true); select * from items where id = 2; $$;
begin; with s as (select c.* from says() c) select count(t), json_agg(t), current_setting('api.headers', true) from (select x.* from s as x) t; commit;
begin read only; select adds(); rollback;
begin read only; with s as (select c.v from (select adds() v) c) select json_agg(t.v) from (select x.* from s as x) t; rollback;
select color(3) ~~* 'x';
set client_min_messages = warning;
drop schema api cascade;
