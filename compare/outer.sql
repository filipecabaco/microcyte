-- Rows as values: those that an outer join leaves out, those that are all null, and what JSON makes of them.
create table a(id int primary key, n text); create table b(id int, x int, y text); insert into a values (1,'p'),(2,'q'),(3,'r'); insert into b values (1,null,null),(2,5,'q');
select a.id, count(s), array_agg(s), max(s::text) from a left join (select x, y from b where b.id = 1) s on a.id < 3 group by 1 order by 1;
with c as (select x, y from b where id = 1) select a.id, c, to_jsonb(c), c is not null, c.* from a left join c on a.id = 2 order by 1;
select a.id, u, row_to_json(u) from a left join (select x from b union select null) u on a.id = 2 order by 1, u.x;
select a.id, u, row_to_json(u) from (select null::int z order by 1 limit 1) u right join a on a.id = 2 order by 1;
select to_jsonb(l), to_jsonb(r) from (select null::int p) l full join (select null::int q) r on l.p = r.q order by 1, 2;
select a.id, to_jsonb(s), to_jsonb(t) from a left join ((select null::int k) s left join (select null::int j) t on true) on a.id = 1 order by 1;
select to_jsonb(s) from a join (select null::int k) s on a.id = 1;
select * from a left join (select null::int k) s on a.id = 1 order by 1;
select a.*, s.* from a left join (select null::int k) s on a.id = 1 order by 1;
select to_jsonb(s) from a left join (select x, y from b) s on true group by s.x, s.y;
select s from a left join (select distinct x, y from b) s on s.x = a.id + 3 order by a.id;
create view v as select a.id, to_jsonb(s) j from a left join (select x, y from b where id = 1) s on a.id = 1; select * from v order by 1; select pg_get_viewdef('v');
create function f(out p int, out q int) language sql as 'select null::int, null::int'; select a.id, f, to_jsonb(f) from a left join f() on a.id = 1 order by 1;
select a.id, to_jsonb(v) from a left join (values (null::int, null::int)) v(m, n) on a.id = 1 order by 1;
select a.id, to_jsonb(s) from a left join lateral (select x from b where b.id = a.id limit 1) s on true order by 1;
update a set n = (to_jsonb(s))::text from b left join (select null::int z) s on b.id = 1 where b.id = a.id returning a.*;
merge into a using (select 1 as i, null::int as j union all select 9, 9) s on a.id = s.i when matched then update set n = 'm' when not matched by source then delete returning merge_action(), to_jsonb(s), a.id;
select json_agg(row_to_json(a)) from a; select json_agg(a) from a; select json_agg(s) from a left join (select x from b) s on true; select json_agg(row(1,2)) from a; select json_agg(a.*) from a; select json_agg(x) from (select * from a) x; select json_agg(case when a.id > 0 then row_to_json(a) end) from a; select json_agg(json_build_object('a', 1)) from a; select json_agg(a) filter (where id = 1) over () from a;
select json_agg(row_to_json(s)) from a left join (select x from b) s on true;
insert into a values (5,'z'),(6,'y'); select json_agg(row_to_json(a)) from a; select json_agg(a) from a; select json_agg(a.*) from a; select json_agg(row(id, n)) from a; select jsonb_agg(row(id, n)) from a; select json_agg(a) filter (where id > 1) over () from a; select json_agg(s order by s.x) from a left join (select x from b) s on true; select json_agg(array[id]) from a; select to_json(array_agg(a)) from a;

-- As a web API asks it, and who may look at a table without columns.
create table ta(id int, name text); create table tb(id int, a int, name text); insert into ta values (1,'n'),(2,null),(3,null); insert into tb values (1,1,'t1'),(2,2,'t2'),(3,9,'t3');
select b.name, row_to_json(x.*)::jsonb from tb b left join lateral (select a.name from ta a where a.id = b.a) x on true where x is distinct from null order by 1;
select b.name from tb b left join lateral (select a.name from ta a where a.id = b.a) x on true where x is not distinct from null;
select b.name, x = x, x is null, x is distinct from row(null::text), x is distinct from x from tb b left join lateral (select a.name from ta a where a.id = b.a) x on true order by 1;
create function r1() returns record language sql as 'select * from ta limit 1'; create function rn() returns setof record language sql as 'select * from ta';
create function rp() returns record language plpgsql as $$ declare r record; begin select 1 as k, 'z'::text as l into r; return r; end $$;
select r1(); select rn(); select to_json(r1()), row_to_json(r1()); select to_json(rn()); select json_agg(x.s) from (select rn() s) x; select json_agg(x.s) from (select r1() s) x; select to_jsonb(rp()); select rp();
select to_jsonb(row(1, 'a')), row_to_json(row(1, 'a'::text));
select json_agg(x) from (select rn() s) x;
create table p0(); create role outer_z1; grant usage on schema public to outer_z1; set role outer_z1; select * from p0; select p0.* from p0; select count(*) from p0; select 1 from p0; select count(*) from ta; select 1 from ta; select exists (select from ta); reset role; grant select on p0 to outer_z1; set role outer_z1; select * from p0; reset role;
create view vs as select * from ta; create function t205() returns trigger language plpgsql as $$ begin update ta set id = new.id, name = new.name; perform set_config('response.status', '205', true); return new; end $$; create trigger t205 instead of update on vs for each row execute function t205();
begin; with s as (update vs set name = b.name from (select '[{"name":"u"}]'::json as j) p, lateral (select name from json_to_recordset(p.j) as _(name text)) b where vs.id = '1' returning 1) select count(t), nullif(current_setting('response.status', true), '') from (select * from s) t; rollback;
with s as (update vs set name = 'q' where id = 1 returning 1) select count(t), count(*) from (select * from s) t;
drop owned by outer_z1; drop role outer_z1;

-- A row that a query gives is compared part by part, and is null when there is none.
select (1, 'a'::text) > (select 1, 'b'::text where false), (1, 'a'::text) = (select 1, 'a'::text), (1, null::text) = (select 1, null::text), (1, 'a'::text) is distinct from (select 1, 'a'::text);
select coalesce((id, n) > (select x.id, x.n from a x where x.id = 99), true) from a order by id;
