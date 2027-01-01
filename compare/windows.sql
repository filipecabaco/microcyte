-- Window functions.
create table pay (id int primary key, dept text, name text, salary int, bonus numeric(8,2), rate float8, since date, at timestamp, big int8);
insert into pay values
  (1, 'dev', 'ann', 5200, 10.50, 1.5, '2024-01-10', '2024-01-10 10:00', 9223372036854775807), (2, 'dev', 'bob', 4200, null, 2.25, '2024-01-15', '2024-01-10 11:30', 5),
  (3, 'dev', 'cat', 4200, 7.25, 0.1, '2024-02-01', '2024-01-11 10:00', 9223372036854775800), (4, 'ops', 'dan', 3900, 1.00, null, '2024-02-28', null, -9223372036854775808),
  (5, 'ops', 'eve', 3500, 2.00, 0.2, null, '2024-01-12 09:00', null), (6, 'hr', 'fay', 3900, 3.10, 3, '2024-03-31', '2024-02-10 10:00', 0),
  (7, null, 'gus', null, 4.00, 0.3, '2024-04-30', '2024-02-10 10:00', 1), (8, null, 'hal', 6000, null, null, '2024-01-10', '2024-03-01 00:00', 2);
-- numbers
select id, row_number() over (order by id), rank() over (order by salary), dense_rank() over (order by salary), percent_rank() over (order by salary), cume_dist() over (order by salary) from pay order by id;
select id, dept, row_number() over (partition by dept order by salary desc, id), rank() over (partition by dept order by salary desc nulls last) from pay order by id;
select id, ntile(3) over (order by id), ntile(20) over (order by id), ntile(1) over (order by id), ntile(null) over () from pay order by id;
select ntile(0) over () from pay;
select ntile(0) over () from pay where false;
select row_number() over (), rank() over (), dense_rank() over (), percent_rank() over (), cume_dist() over () from (values (1), (2)) t;
select row_number() over ();
-- neighbours
select id, lag(name) over (order by id), lead(name) over (order by id), lag(name, 2) over (order by id), lead(name, 2, 'none') over (order by id), lag(id, 0) over (order by id), lag(id, -1) over (order by id), lag(id, null) over (order by id) from pay order by id;
select id, lag(salary, id) over (order by id), lead(salary, 1, 0.5) over (order by id), lag(id, 1, id * 10) over (partition by dept order by id) from pay order by id;
select lag('x') over () from pay;
select last_value(null) over () from pay;
select id, lag('x', 1, 'y') over (order by id), pg_typeof(lag('x', 1, 'y') over ()), pg_typeof(lead(id, 1, 2.5) over ()), pg_typeof(ntile(2) over ()), pg_typeof(row_number() over ()), pg_typeof(cume_dist() over ()) from pay order by id limit 2;
select id, first_value(name) over w, last_value(name) over w, nth_value(name, 2) over w, nth_value(name, 9) over w from pay window w as (partition by dept order by id) order by id;
select nth_value(id, 0) over () from pay;
select nth_value(id, null) over () from pay limit 1;
-- aggregates
select id, sum(salary) over (), sum(salary) over (order by id), sum(salary) over (partition by dept), count(*) over (partition by dept order by salary), avg(salary) over (order by id) from pay order by id;
select id, min(name) over w, max(bonus) over w, sum(bonus) over w, avg(rate) over w, sum(rate) over w, count(bonus) over w from pay window w as (order by id rows 2 preceding) order by id;
select id, string_agg(name, ',') over (order by id), array_agg(name) over (partition by dept order by id), bool_or(salary > 5000) over (order by id), every(salary > 4000) over (order by id) from pay order by id;
select id, json_agg(salary) over (order by id rows 1 preceding), jsonb_agg(name) over (partition by dept order by id), jsonb_object_agg(name, id) over (order by id rows 1 preceding) from pay order by id;
select id, count(*) filter (where salary > 4000) over (order by id), string_agg(name, '-') filter (where id % 2 = 0) over (order by id) from pay order by id;
select id, sum(big) over (order by id) from pay order by id;
-- frames
select id, sum(id) over (order by id rows between 1 preceding and 1 following), sum(id) over (order by id rows between current row and unbounded following), sum(id) over (order by id rows between 2 following and 3 following), sum(id) over (order by id rows between 3 preceding and 2 preceding) from pay order by id;
select id, count(*) over (order by id rows between 3 following and 1 following), count(*) over (order by id rows between unbounded preceding and 2 preceding), array_agg(id) over (order by id rows between 1 preceding and 0 preceding) from pay order by id;
select id, salary, array_agg(id) over (order by salary, id groups between 1 preceding and 1 following), array_agg(id) over (order by salary groups current row), array_agg(id) over (order by salary groups between 1 following and 2 following), count(*) over (order by salary groups 1 preceding), count(*) over (order by salary groups between 2 preceding and 1 preceding) from pay order by id;
select id, salary, count(*) over (order by salary range between 300 preceding and 300 following), count(*) over (order by salary desc range between 300 preceding and current row), count(*) over (order by salary nulls first range 1000 preceding), count(*) over (order by salary range between 1 following and unbounded following) from pay order by id;
select id, count(*) over (order by big range 10 preceding), count(*) over (order by big range between 10 following and unbounded following), count(*) over (order by big desc range between current row and 9223372036854775807 following) from pay order by id;
select id, count(*) over (order by bonus range between 2.5 preceding and 1 following), count(*) over (order by rate range between 0.2 preceding and 0.1 following), count(*) over (order by rate range 1 preceding) from pay order by id;
select id, count(*) over (order by since range '1 month' preceding), count(*) over (order by since desc range between interval '20 days' preceding and '5 days' following), count(*) over (order by at range between '1 day 2 hours' preceding and '0' following) from pay order by id;
select id, array_agg(id) over (order by salary, id rows between 2 preceding and 2 following exclude current row), array_agg(id) over (order by salary groups between 1 preceding and 1 following exclude group), array_agg(id) over (order by salary groups between 1 preceding and 1 following exclude ties), sum(id) over (order by id rows unbounded preceding exclude no others) from pay order by id;
select id, first_value(id) over w, last_value(id) over w, nth_value(id, 2) over w from pay window w as (order by id rows between 2 preceding and 1 following exclude current row) order by id;
select id, first_value(id) over w, last_value(id) over w, nth_value(id, 2) over w from pay window w as (order by salary, id groups between 2 preceding and 1 following exclude ties) order by id;
select sum(id) over (order by id rows -1 preceding) from pay;
select sum(id) over (order by id rows null preceding) from pay;
select sum(id) over (order by id rows between current row and null following) from pay;
select sum(id) over (order by id range -1 preceding) from pay;
select sum(id) over (order by since range '-1 day' preceding) from pay;
select sum(id) over (order by name range 1 preceding) from pay;
select sum(id) over (order by id range 1.5 preceding) from pay;
select sum(id) over (order by since range 1 preceding) from pay;
select sum(id) over (order by id, name range 1 preceding) from pay;
select sum(id) over (range 1 preceding) from pay;
select sum(id) over (groups 1 preceding) from pay;
select sum(id) over (order by id rows id preceding) from pay;
select sum(id) over (order by id rows 'x' preceding) from pay;
select sum(id) over (order by id rows true preceding) from pay;
select sum(id) over (order by id rows sum(1) preceding) from pay;
select sum(id) over (rows unbounded following) from pay;
select sum(id) over (rows between current row and unbounded preceding) from pay;
select sum(id) over (rows between current row and 1 preceding) from pay;
select sum(id) over (rows between 1 following and current row) from pay;
select sum(id) over (rows 1 following) from pay;
-- windows with names
select id, sum(id) over w, sum(id) over (w order by id), rank() over (w order by name desc) from pay window w as (partition by dept) order by id;
select id, sum(id) over v from pay window w as (partition by dept), v as (w order by id desc rows 1 preceding) order by id;
select sum(id) over nope from pay;
select sum(id) over (nope order by id) from pay;
select sum(id) over (w partition by id) from pay window w as (order by id);
select sum(id) over (w order by id) from pay window w as (order by id);
select sum(id) over (w) from pay window w as (order by id rows 1 preceding);
select sum(id) over (w rows 1 preceding) from pay window w as (order by id rows 1 preceding);
select 1 from pay window w as (order by id), w as (order by name);
select 1 from pay window w as (order by nothing);
select 1 from pay window v as (w), w as (order by id);
-- with everything else
select dept, count(*), sum(sum(salary)) over (order by dept), rank() over (order by count(*) desc, dept) from pay group by dept order by dept;
select dept, sum(salary) * 100 / sum(sum(salary)) over () as share from pay group by dept having count(*) > 1 order by 2, 1;
select salary / 1000 as k, row_number() over (order by salary / 1000) from pay group by salary / 1000 order by 1;
select dept, sum(salary) over (partition by dept) from pay group by dept;
select id from pay order by row_number() over (order by name desc) limit 3;
select distinct dept, count(*) over (partition by dept) from pay order by 1;
select distinct on (dept) dept, id, row_number() over (order by id desc) from pay order by dept, id;
select * from (select id, dept, row_number() over (partition by dept order by salary desc, id) as n from pay) t where n = 1 order by id;
with r as (select id, rank() over (order by salary desc nulls last) as place from pay) select p.name, r.place from pay p join r using (id) where r.place <= 3 order by place, name;
select id, (select count(*) over () from pay q where q.dept = p.dept limit 1) from pay p order by id;
select id, (select sum(p.id) over ()) from pay p order by id;
select id, row_number() over (order by id) + 1 as next, coalesce(lag(id) over (order by id), 0) as last, case when row_number() over (order by id) > 4 then 'b' else 'a' end from pay order by id;
select id, generate_series(1, 2), row_number() over (order by id) from pay order by 1, 2 limit 5;
select id, rank() over (order by salary) from pay where salary is not null union all select 0, 0 order by 1, 2;
select row_number() over (partition by (select 1) order by id) from pay limit 2;
select to_jsonb(t) from (select id, row_number() over (order by id) from pay) t limit 1;
create table ranked as select id, dense_rank() over (order by dept) as d from pay;
select * from ranked order by id;
insert into ranked select 100 + id, count(*) over () from pay where id < 3;
select * from ranked where id > 100 order by id;
update ranked r set d = s.n from (select id, row_number() over (order by id desc) as n from ranked) s where s.id = r.id;
select * from ranked order by id;
-- the order that rows come out in
select dept, name, row_number() over (partition by dept order by name) from pay;
select name, salary, rank() over (order by salary desc, id) from pay;
select name, rank() over (order by salary), rank() over (order by name desc) from pay;
select name, sum(id) over (order by name desc), rank() over (partition by dept order by id) from pay;
select id, rank() over (partition by dept order by dept desc, id) from pay;
-- far away
create table far (id int, f float8, t timestamp, i interval, n numeric, s int2, c time, b bool, u uuid, z timestamptz);
insert into far values (1, 'infinity', '2023-12-31 12:00', '1 day', 1, 32767, '10:00', true, '00000000-0000-0000-0000-000000000001', '2024-01-01 00:00+00'), (2, '-infinity', '2024-05-01', '2 days', 1.5, -32768, '11:00', false, null, '2024-01-01 12:00+00'),
  (3, 'nan', '2024-01-01', '36 hours', null, 0, '12:00', null, null, null), (4, 0, '2024-01-02', '-1 day', 2, 1, '23:00', true, null, '2024-01-02 00:00+00');
select id, count(*) over (order by f range between 1 preceding and 1 following) from far order by id;
select id, count(*) over (order by t range between '1 day' preceding and '1 day' following) from far order by id;
select id, count(*) over (order by i range between '12 hours' preceding and '12 hours' following), count(*) over (order by z desc range '12 hours' preceding) from far order by id;
select id, count(*) over (order by n range between 0.5 preceding and 0.5 following) from far order by id;
select id, count(*) over (order by s range between 1 preceding and 1 following), count(*) over (order by s range between 40000 preceding and 40000::int8 following) from far order by id;
select id, count(*) over (order by b range 1 preceding) from far;
select id, count(*) over (order by u range 1 preceding) from far;
select id, count(*) over (order by f range 'nan' preceding) from far;
select id, max(t) over (order by t), min(i) over (order by id rows 1 preceding), max(z) over (partition by b order by id), min(c) over (order by id desc) from far order by id;
drop table far;
-- what is not allowed
select row_number() from pay;
select lag(id) from pay;
select lower(name) over () from pay;
select nothing(name) over () from pay;
select row_number(1) over () from pay;
select lag() over () from pay;
select lag(id, 'x') over () from pay;
select lag(id, 1, 'x') over () from pay;
select lag(id, 1, now()) over () from pay;
select ntile(2.5) over () from pay;
select count(distinct id) over () from pay;
select string_agg(name, ',' order by id) over () from pay;
select row_number() filter (where true) over () from pay;
select id from pay where row_number() over () = 1;
select id from pay group by row_number() over (), id;
select dept from pay group by dept having row_number() over () = 1;
select sum(row_number() over ()) from pay;
select sum(id) filter (where row_number() over () = 1) from pay;
select sum(sum(id) over ()) over () from pay;
select sum(id) over (order by row_number() over ()) from pay;
select sum(id) over (order by sum(id)) from pay;
select p.id from pay p join pay q on row_number() over () = 1;
select 1 limit row_number() over ();
values (row_number() over ());
update pay set salary = row_number() over ();
delete from pay where row_number() over () = 1;
insert into pay (id) values (row_number() over ());
insert into pay (id) values (50) returning row_number() over ();
create table bad (a int default row_number() over ());
create table bad (a int check (row_number() over () > 0));
create index on pay ((row_number() over ()));
create index on pay (id) where row_number() over () > 1;
select id, row_number() over () from pay for update;
select sum(id) over (order by to_json(id)) from pay;
select sum(id) over (partition by to_json(id)) from pay;
select sum(id) over (order by id from pay;
select sum(id) over (partition id) from pay;
select sum(id) over from pay;
drop table pay, ranked;
