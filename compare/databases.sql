-- What a statement sees of other databases.
select datname from pg_database where datname = current_database();
select count(*) from pg_database where datname = current_database();
select count(*) > 0 from pg_database;
select count(datname) > 0, count(*) filter (where datname = current_database()) from pg_database;
prepare d(text) as select datname, pg_get_userbyid(datdba) = current_user from pg_database where datname = $1;
execute d(current_database());
execute d('none_such');
select count(*) from pg_database where datname = $1 \bind none_such \g
select datname = (select datname from pg_database where datname = current_database()) from pg_database where datname = current_database();
select d.datname from pg_database d join pg_database e using (oid) where e.datname = current_database();
select exists(select 1 from pg_database where datname = current_database());
comment on database none_such is 'x';
alter database none_such set work_mem = '4MB';
select has_database_privilege('none_such', 'connect');
select has_database_privilege(current_database(), 'connect');
-- Counting holds no rows.
create table c (a int, b text);
insert into c select g, g::text from generate_series(1, 2000) g;
select count(*) from c;
select count(*) from c where a > 1000;
select count(*), 5, count(*) filter (where random() < 2) from c where b like '1%' and (select true);
select count(*), (select count(*) from c x) from c;
select count(*) from c where a in (select a + 1 from c);
select count(*), sum(1), min(2), count(a) from c;
select count(*) from c having count(*) > 5;
select (select count(*) from c where a < o.a) from c o where a < 4 order by 1;
select count(c) from c;
select count(*) from c group by a > 1000 order by 1;
create table cp (a int) partition by range (a);
create table cp1 partition of cp for values from (0) to (10);
create table cp2 partition of cp for values from (10) to (20);
insert into cp select generate_series(0, 19);
select count(*) from cp;
select count(*) from cp where a > 5;
select count(*) from cp where tableoid = 'cp1'::regclass;
select count(*) from cp c1 join cp c2 using (a);
explain (analyze, costs off, timing off, summary off, buffers off) select count(*) from c where a > 1000;
alter role current_user in database none_such set work_mem = '4MB';
-- What only reads makes and drops no databases.
set default_transaction_read_only = on;
create database never_made;
drop database if exists never_made;
alter database never_made owner to current_user;
reset default_transaction_read_only;
begin read only;
create database never_made;
rollback;
