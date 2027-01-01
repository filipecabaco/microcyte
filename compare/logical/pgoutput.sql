-- What pgoutput says, without the numbers that differ. Needs a Postgres with wal_level = logical.
\set VERBOSITY terse
create type mood as enum('a','b'); create domain dd as varchar(5); create schema o;
create table t(id int primary key, a text, b numeric(6,2), c bool, d timestamptz, e uuid, f jsonb, g int[], h bytea, i float8, m mood, n dd, v varchar(3), "Q q" date, iv interval, s int generated always as (id*2) stored);
create table f(a int, b text); alter table f replica identity full; create table n(a int); alter table n replica identity nothing; create table o.x(a int primary key, b int, c int);
create table pa(a int primary key, b text) partition by list(a); create table pa1 partition of pa for values in (1); create table pa2 partition of pa for values in (2);
create table idx(a int, b int not null unique); alter table idx replica identity using index idx_b_key;
create publication p for table t, f, pa, idx; create publication pc for table o.x (a,b) where (a > 5); create publication pi for all tables with (publish='insert'); create publication pr for table pa with (publish_via_partition_root=true); create publication ps for tables in schema o;
select slot_name from pg_create_logical_replication_slot('s','pgoutput',true);
set timezone='UTC';
insert into t values (1,'a',1.5,true,'2024-01-02 03:04:05.678+00','11111111-2222-3333-4444-555555555555','{"a":1}','{1,null,3}','\xdead',1.25,'b','dom','xyz','2024-02-03','1 day 02:00'); insert into t(id) values (2);
update t set a='zz' where id=1; update t set id=7 where id=1; delete from t where id=7;
insert into f values (1,null),(2,'x'); update f set b='y' where a=1; delete from f;
begin; insert into n values (1); insert into o.x values (1,2,3),(6,7,8); commit; update o.x set a=10 where a=1; update o.x set a=2 where a=6; update o.x set b=4 where a=10; delete from o.x;
insert into pa values (1,'x'),(2,'y'); update pa set b='q'; delete from pa where a=1; truncate pa, t; truncate o.x cascade;
insert into idx values (1,2); update idx set a=3; update idx set b=3; delete from idx; alter table f add z int; insert into f values (1,'a',2);
select pg_logical_emit_message(true,'p','hi') is null, pg_logical_emit_message(false,'p','hey') is null;
create temp table r(k text, n serial, x bytea);
\set q 'insert into r(k,x) select :k, data from pg_logical_slot_peek_binary_changes('
\set k '''1 p'''
:q 's',null,null,'proto_version','1','publication_names','p');
\set k '''2 pc'''
:q 's',null,null,'proto_version','1','publication_names','pc');
\set k '''3 pi'''
:q 's',null,null,'proto_version','2','publication_names','pi','messages','true');
\set k '''4 pr'''
:q 's',null,null,'proto_version','4','publication_names','pr','binary','true');
\set k '''5 ps'''
:q 's',null,null,'proto_version','1','publication_names','ps');
\set k '''6 all'''
:q 's',null,null,'proto_version','1','publication_names','p,ps,pr','binary','true');
\set k '''7 pcps'''
:q 's',null,null,'proto_version','1','publication_names','pc,pi');
select k, case get_byte(x,0) when 66 then 'B' when 67 then 'C' when 82 then 'R '||encode(substr(x,6),'escape') when 89 then 'Y '||encode(substr(x,6),'escape') when 77 then 'M '||encode(substr(x,2,1),'hex')||encode(substr(x,11),'escape') when 84 then 'T '||encode(substr(x,2,5),'hex')||' '||length(x) else chr(get_byte(x,0))||' '||encode(substr(x,6),'escape') end from r order by k, n;
select * from pg_logical_slot_peek_binary_changes('s',null,null,'proto_version','1','publication_names','nope');
select slot_name from pg_create_logical_replication_slot('s','pgoutput',true);
select * from pg_logical_slot_peek_binary_changes('s',null,null);
select slot_name from pg_create_logical_replication_slot('s','pgoutput',true);
select * from pg_logical_slot_peek_binary_changes('s',null,null,'proto_version','1');
select slot_name from pg_create_logical_replication_slot('s','pgoutput',true);
select * from pg_logical_slot_peek_binary_changes('s',null,null,'proto_version','9','publication_names','p');
select slot_name from pg_create_logical_replication_slot('s','pgoutput',true);
select * from pg_logical_slot_peek_changes('s',null,null,'proto_version','1','publication_names','p');
