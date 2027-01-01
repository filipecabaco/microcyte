-- Statistics, publications, collations, configurations for text search, rules and event triggers.
create table p(id int, n int, name text);
create table ci(c text, u uuid default null);
create statistics st on n, name from p;
create statistics st on n, name from p;
create statistics if not exists st on n, name from p;
create statistics (dependencies) on n, name from p;
create statistics st3 (mcv, ndistinct) on (n+1), name from p;
create statistics st4 on n from p;
create statistics st4 on (n * 2) from p;
create statistics st5 (foo) on n, id from p;
create statistics st5 on n, n from p;
create statistics st5 on n, nope from p;
create statistics st5 on n, id from nope;
create statistics on id, n, name from p;
select oid > 0, stxrelid::regclass, stxname, stxnamespace::regnamespace, stxkeys, stxkind, stxstattarget, pg_get_statisticsobjdef(oid), pg_get_statisticsobjdef_columns(oid) from pg_statistic_ext order by 3;
\d p
\dX
alter statistics st rename to st9; alter statistics st9 set statistics 100; alter statistics st9 set schema nope; alter statistics st9 owner to me;
alter statistics nope rename to x;
alter table p rename column n to m;
\d p
alter table p drop column name;
\d p
comment on statistics st9 is 'x';
drop statistics nope; drop statistics if exists nope; drop statistics st9, st4;
create publication pb for table p;
create publication pb for table p;
create publication pc for all tables with (publish = 'insert, update', publish_via_partition_root);
create publication pd for tables in schema public;
create publication pe;
create publication pf for table p (id) where (id > 1), ci;
create publication pg for table nope;
create publication ph with (publish = 'foo'); create publication ph with (foo = 1);
\dRp
\dRp+
\d p
select * from pg_publication_tables order by 1,2,3;
alter publication pb add table ci; alter publication pb add table ci; alter publication pb drop table p; alter publication pb drop table p; alter publication pb set table p, ci; alter publication pb set (publish = 'delete'); alter publication pb rename to pbb; alter publication pbb owner to me; alter publication pc add table p; alter publication nope add table p;
drop publication nope; drop publication if exists nope; drop publication pbb, pc;
comment on publication pd is 'x';
create view v as select 1 a; create publication pv for table v;
create collation c1 (locale = 'C'); create collation c1 from "C"; create collation c2 from "C"; create collation if not exists c2 from "C"; create collation c3 (provider = icu, locale = 'und', deterministic = false); create collation c4 (locale = 'nope'); create collation c5 (provider = builtin, locale = 'C.UTF-8'); create collation c6 (provider = builtin, locale = 'C'); create collation c7 (lc_collate = 'C', lc_ctype = 'C');
\dO
create table co(a text collate c1);
\d co
select 'a' < 'B' collate c1;
drop collation c1; drop collation nope; drop collation if exists nope; alter collation c2 rename to c22; drop collation c22; comment on collation c5 is 'x';
create text search configuration ts (copy = simple); create text search configuration ts (copy = simple); create text search configuration t2 (parser = default); create text search configuration t3 (copy = nope); create text search configuration t3 (foo = 1);
\dF
alter text search configuration ts rename to tt; drop text search configuration tt; drop text search configuration nope; drop text search configuration if exists nope;
create rule r as on insert to p do nothing;
create rule r as on insert to p do nothing;
create or replace rule r as on insert to p do instead nothing;
create rule r2 as on delete to p where old.id > 1 do instead nothing;
create rule r3 as on update to p do also nothing;
\d p
select * from pg_rules order by 1,2,3;
select rulename, ev_type, is_instead, ev_enabled, pg_get_ruledef(oid), pg_get_ruledef(oid, true) from pg_rewrite where ev_class = 'p'::regclass order by 1;
insert into p values (1, 2); insert into p values (1, 2) returning id; insert into p values (nope); insert into p values (1,2) on conflict do nothing;
alter rule r on p rename to rr; alter rule nope on p rename to x; drop rule rr on p; drop rule nope on p; drop rule if exists nope on p; drop rule if exists nope on nope;
comment on rule r2 on p is 'x';
create rule rx as on select to p do instead nothing;
create rule rx as on insert to v do instead nothing; insert into v values (1); 
create function et() returns event_trigger language plpgsql as $$ begin raise notice '% %', tg_event, tg_tag; end $$;
create function nt() returns int language sql as 'select 1';
create event trigger e1 on ddl_command_end execute function et();
create event trigger e2 on ddl_command_start when tag in ('CREATE TABLE', 'DROP TABLE') execute function et();
create event trigger e2 on ddl_command_start execute function et();
create event trigger e3 on foo execute function et(); create event trigger e3 on ddl_command_start when tag in ('FOO') execute function et(); create event trigger e3 on ddl_command_start when foo in ('FOO') execute function et(); create event trigger e3 on ddl_command_start execute function nt(); create event trigger e3 on ddl_command_start execute function nofn();
create table ev(a int); alter table ev add b int; drop table ev; insert into p values (1,2); create view ev2 as select 1 x; comment on view ev2 is 'x'; grant select on p to public; create table ev3 as select 1 a; select 1 as a into ev4; create type e5 as enum ('a'); create index on p(id); create function ef() returns int language sql as 'select 1'; truncate p; reindex table p; create schema es create table est(a int); create role er; drop role er; create sequence sq; create temp table tt(a int);
\dy
select evtname, evtevent, evtowner, evtfoid::regproc, evtenabled, evttags from pg_event_trigger order by 1;
alter event trigger e1 disable; alter event trigger e2 enable always; alter event trigger e2 rename to e22; alter event trigger nope disable; alter event trigger e22 owner to me;
drop function et(); comment on event trigger e1 is 'x'; drop event trigger nope; drop event trigger if exists nope; drop event trigger e1, e22;
drop event trigger e1; drop event trigger e22; select et();
select tablename, rulename from pg_rules order by 1, 2;
create table lone (a int, b int, c int);
create statistics ls on a, b from lone;
create schema extra;
create statistics extra.ls2 (ndistinct) on b, c from lone;
create collation extra.cc from "C";
drop schema extra;
alter statistics ls set schema extra;
drop schema extra cascade;
select stxname from pg_statistic_ext where stxrelid = 'lone'::regclass;
create rule quiet as on update to lone do instead nothing;
update lone set a = 1 returning a;
update lone set a = 1;
delete from lone;
drop table lone;
select count(*) from pg_rules where tablename = 'lone';
create table n1 (a int, b text);
create publication px for table n1 (a), n1;
create publication px for table n1 where (b = 'x') with (publish_via_partition_root = true);
select pubname, puballtables, pubinsert, pubupdate, pubdelete, pubtruncate, pubviaroot from pg_publication where pubname = 'px';
alter table n1 rename b to bb;
select tablename, attnames, rowfilter from pg_publication_tables where pubname = 'px';
drop table n1;
select * from pg_publication_tables where pubname = 'px';
create function stop() returns event_trigger language plpgsql as $$ begin raise exception 'no % today', tg_tag; end $$;
create event trigger no_drop on ddl_command_start when tag in ('DROP TABLE') execute function stop();
create table kept (a int);
drop table kept;
select * from kept;
drop event trigger no_drop;
drop table kept;
