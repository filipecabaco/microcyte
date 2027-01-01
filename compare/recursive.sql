-- WITH RECURSIVE.
with recursive t(n) as (values (1) union all select n + 1 from t where n < 5) select n from t;
with recursive t(n) as (values (1) union all select n + 1 from t where n < 5) select sum(n), count(*) from t;
with recursive t(n) as (select 1 union all select n + 1 from t) select n from t limit 4;
with recursive t(n) as (select 1 union select (n + 1) % 4 from t) select n from t order by n;
create table emp (id int primary key, boss int references emp, name text);
insert into emp values (1, null, 'ann'), (2, 1, 'bob'), (3, 1, 'cy'), (4, 2, 'di'), (5, 4, 'ed'), (6, null, 'fay');
with recursive under as (select id, name, 0 as depth, name as path from emp where boss is null union all select e.id, e.name, u.depth + 1, u.path || '/' || e.name from emp e join under u on e.boss = u.id) select * from under order by path;
with recursive up(id, boss) as (select id, boss from emp where id = 5 union select e.id, e.boss from up, emp e where e.id = up.boss) select id from up order by id;
with recursive f(a, b) as (values (0::numeric, 1::numeric) union all select b, a + b from f where b < 1000) select a from f;
with recursive a as (select 1 as x), b as (select x + 1 as y from a union all select y + 1 from b where y < 4) select * from b;
with recursive t(n) as (select 1 union all select n + 1 from t where n < 3), s as (select n * 10 as m from t) select * from s join t on s.m = t.n * 10 order by 1;
select x.n from (with recursive t(n) as (select 1 union all select n + 1 from t where n < 3) select * from t) x order by 1 desc;
select id, (with recursive t as (select e.id as n union all select n + 1 from t where n < 7) select count(*) from t) from emp e order by id;
with recursive t as (select 1 as n, array[1] as seen union all select n + 1, seen || (n + 1) from t where n < 3) select * from t;
with recursive t(n) as (select 1 union all select t.n + g from t, generate_series(1, 2) g where t.n < 3) select n from t order by n;
-- refused
with recursive t(n) as (select 1 union all select n + 1.5 from t where n < 3) select * from t;
with recursive t(n) as (select 'a' union all select n || 'b' from t where length(n) < 3) select * from t;
with recursive t(n) as (select n from t union all select 1) select * from t;
with recursive t(n) as (select n from t) select * from t;
with recursive t(n) as (select 1 union all select a.n + b.n from t a, t b where a.n < 5) select * from t;
with recursive t(n) as (select 1 union all select max(n) + 1 from t where n < 5) select * from t;
with recursive t(n) as (select 1 union all select 2 where exists (select 1 from t)) select * from t;
with recursive t(n) as (select 1 union all select n + 1 from t where n < 5 order by 1) select * from t;
with recursive t(n) as (select 1 union all select n + 1 from t where n < 5 limit 2) select * from t;
with recursive t(n, m) as (select 1 union all select n + 1 from t where n < 5) select * from t;
with recursive t(n) as (select 1 union all select n + 1, 2 from t where n < 5) select * from t;
with recursive t(n) as (select 1 intersect select n + 1 from t) select * from t;
with t(n) as (select 1 union all select n + 1 from t where n < 5) select * from t;
-- views
create recursive view nums(n) as values (1) union all select n + 1 from nums where n < 4;
select * from nums;
\d+ nums
select pg_get_viewdef('nums'::regclass);
create or replace recursive view nums(n) as select 1 union all select n + 1 from nums where n < 2;
select * from nums;
create view tree as with recursive t as (select id, name from emp where boss is null union all select e.id, e.name from emp e, t where e.boss = t.id) select * from t;
select * from tree order by id;
alter table emp rename column name to title;
\d+ tree
select * from tree order by id;
create recursive view bad as select 1;
create function upto(top int) returns setof int language sql as $$ with recursive t(n) as (select 1 union all select n + 1 from t where n < top) select n from t $$;
select * from upto(3);
prepare p(int) as with recursive t(n) as (select $1 union all select n + 1 from t where n < 5) select n from t;
create table made as with recursive t(n) as (select 1 union all select n + 1 from t where n < 5) select n from t;
select count(*) from made;
insert into made with recursive t(n) as (select 10 union all select n + 1 from t where n < 12) select n from t returning n;
drop view nums, tree;
