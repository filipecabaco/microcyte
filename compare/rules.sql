-- Rules that do something.
create table t (id serial primary key, a int, b text); create table u (x text, n int); create table log (what text, id int, v int);
create rule r1 as on insert to t do also insert into log values ('ins', new.id, new.a);
create rule r2 as on update to t where new.a <> old.a do also insert into log (what, id) select 'upd', old.id from u where u.n = new.a;
create rule r3 as on delete to t do also (delete from log where id = old.id; update u set n = old.a, x = 'z' where x = old.b);
create rule r4 as on delete to u where old.n = 5 do instead nothing;
create rule r5 as on update to u do also insert into log default values;
create rule r6 as on insert to u do instead insert into log (what, v) values (new.x, new.n), ('b', 2) returning what, v;
create view vt as select id as xx, a as y from t; 
create rule v1 as on insert to vt do instead insert into t (id, a) values (new.xx, new.y) returning id, a;
create rule v2 as on update to vt do instead update t as q set a = new.y from u where q.id = old.xx and u.n = 1 returning q.id, q.a;
create rule v3 as on delete to vt do instead delete from t using u where t.id = old.xx;
select rulename, definition from pg_rules where tablename in ('t','u','vt') order by 1;
select rulename, pg_get_ruledef(r.oid, true) from pg_rewrite r where ev_class in ('t'::regclass,'u'::regclass,'vt'::regclass) order by 1;
insert into t (a, b) values (1, 'x'), (2, 'y'); select * from t; select * from log;
update t set a = a + 1; delete from t where id = 1; select * from log;
insert into u values ('k', 5) returning *; insert into u values ('k', 5) returning x; insert into u values ('k', 5) returning n + 1 as m, x;
\d t
\d vt
alter table t drop column a; drop table log; alter table t rename column b to bb; alter table log rename column id to idd; alter table log rename to logg;  select rulename, definition from pg_rules where tablename in ('t','u','vt') order by 1; drop table logg cascade; alter table u alter n type bigint;
create table a (id int primary key, v int, note text default 'none'); create table b (id int, v int, op text); create table c2 (id int, w text); create view j as select a.id, a.v, c2.w from a join c2 on c2.id = a.id;
insert into j values (1, 2, 'w'); 
create rule ji as on insert to j do instead (insert into a (id, v) values (new.id, new.v); insert into c2 values (new.id, new.w)); create rule ju as on update to j do instead (update a set v = new.v where id = old.id; update c2 set w = new.w where id = old.id); create rule jd as on delete to j do instead (delete from c2 where id = old.id; delete from a where id = old.id);
insert into j values (1, 2, 'w'), (2, 3, 'x'), (3, 4, 'y'); insert into j (id, w) select id + 10, w from c2; select * from j order by 1; select * from a order by 1;
update j set v = v + 1, w = w || '!' where id < 3; select * from j order by 1; delete from j where id > 10; select * from j order by 1; select count(*) from c2;
insert into j (nope) values (1); insert into j values (1, 2, 3, 4); insert into j (id, v) values (1); insert into j values ('z', 2); insert into j values (5, 6, 'z') returning id; update j set nope = 1;
create rule keep as on delete to a where old.v > 3 do instead insert into b values (old.id, old.v, 'kept'); delete from a; select * from a; select * from b; 
create rule upd as on update to a where new.v < old.v do instead nothing; update a set v = v - 1; update a set v = v + 5, note = default where v > 0; select * from a;
create rule ins as on insert to a where new.v = 0 do instead insert into b (id, op) values (new.id, 'zero'); insert into a values (20, 0), (21, 1); insert into a (id, v) select 30 + g, g from generate_series(0, 2) g; select * from a order by 1; select * from b order by 1, 2; insert into a values (40, 1) returning id;
insert into a values (1, 1) on conflict do nothing;
alter table a disable rule ins; insert into a values (50, 0); select id, v from a where id = 50; select rulename, ev_enabled from pg_rewrite where ev_class = 'a'::regclass order by 1; alter table a enable rule ins; insert into a values (51, 0); select id from a where id = 51; alter table a enable always rule ins; alter table a enable replica rule ins; insert into a values (52, 0); select id from a where id = 52; alter table a disable rule nope;
drop rule keep on a; create table loop1 (x int); create table loop2 (x int); create rule l1 as on insert to loop1 do also insert into loop2 values (new.x); create rule l2 as on insert to loop2 do also insert into loop1 values (new.x); insert into loop1 values (1); select * from loop1; drop rule l2 on loop2; insert into loop1 values (1), (2); select * from loop2;
-- What cannot be one.
create rule e1 as on insert to a do also insert into b values (old.id); create rule e1 as on delete to a do also insert into b values (new.id); create rule e1 as on insert to a do also insert into nope values (1); create rule e1 as on insert to a do also insert into b values (new.nope); create rule e1 as on insert to a do also insert into b (id) values (new.note); create rule e1 as on insert to a do also update b set nope = 1; create rule e1 as on insert to a do also insert into b values (1, 2, 'x', 4);
create rule e1 as on insert to a do also insert into b values (new.id) returning id, v, op; create rule e1 as on insert to a do instead insert into b values (new.id) returning id; create rule e1 as on insert to a do instead insert into b values (new.id) returning id, op, op; create rule e1 as on insert to a where new.id > 1 do instead insert into b values (new.id) returning id, v, op; create rule e1 as on insert to a do also truncate b; create rule e1 as on insert to a do also ();
-- Prepared, in a function, and with the rows of others.
create function af(n int) returns int language plpgsql as $$ declare r int; begin insert into j values (n, n, 'f'); get diagnostics r = row_count; return r; end $$; select af(70); select * from j where id = 70;
prepare p1 (int, text) as insert into j values ($1, $1 * 2, $2); execute p1 (80, 'p'); select * from j where id = 80; deallocate p1;
create rule ud as on update to b do also insert into c2 select old.id, new.op || a.note from a where a.id = new.v; update b set v = s.id, op = 'up' from (select min(id) as id from a) s where b.id = 20; select * from c2 order by 1, 2; 
create table own (id int, v int); create rule ow as on update to own do also insert into own values (old.id + 100, new.v); insert into own values (1, 1), (2, 2); update own set v = v * 10 where id < 100; select * from own order by 1;
create table nd (id int, v text); create rule nr as on delete to nd do instead update nd set v = 'gone' where id = old.id; insert into nd values (1, 'x'), (2, 'y'); delete from nd where id = 1; select * from nd order by 1; truncate nd;
create role rr; create table sec (x int); create table seclog (x int, who text); create rule sl as on insert to sec do also insert into seclog values (new.x, 'r'); grant insert on sec to rr; set role rr; insert into sec values (1); insert into seclog values (1); update sec set x = 1; reset role; select * from seclog; drop table sec, seclog; drop role rr;
alter table b rename to bb; alter table bb rename op to opp; alter table a rename v to vv; select rulename, definition from pg_rules where tablename in ('a', 'bb', 'j') order by 1; insert into a values (90, 0); select * from bb where id = 90;
alter table c2 add extra int; alter table c2 drop extra; insert into j values (91, 1, 'q'); select * from j where id = 91; alter table c2 drop w; alter table c2 drop w cascade; select rulename from pg_rules where tablename in ('a', 'bb', 'j') order by 1; drop table a cascade; drop view if exists j;
