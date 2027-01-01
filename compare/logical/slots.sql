-- Logical replication slots as functions, with test_decoding. Needs a Postgres with wal_level = logical.
\set VERBOSITY verbose
select slot_name, lsn > '0/0' from pg_create_logical_replication_slot('s1','test_decoding',true);
\x
select slot_name,plugin,slot_type,datoid>0,database,temporary,active,active_pid=pg_backend_pid(),xmin,catalog_xmin is null,restart_lsn is null,confirmed_flush_lsn>=restart_lsn,wal_status,safe_wal_size,two_phase,two_phase_at,inactive_since,conflicting,invalidation_reason,failover,synced from pg_replication_slots;
\x
create table t(id int primary key, a text, b numeric(6,2));
insert into t values (1,'a',1.5),(2,'b',2.5);
update t set a=a||'x'; update t set id=id+10 where id=1; delete from t where id=2;
begin; insert into t values (20,'q',1); savepoint a; insert into t values (21,'r',1); rollback to a; update t set a='z' where id=20; delete from t where id=20; commit;
begin; insert into t values (30); rollback;
truncate t;
create table f(a int, b text); alter table f replica identity full; insert into f values (1,null),(2,'x'); update f set b='y' where a=1; delete from f;
create table n(a int, b text); insert into n values (1,'x'); update n set b='y'; delete from n;
create table k(a int, b int not null unique); alter table k replica identity using index k_b_key; insert into k values (1,2); update k set a=3; update k set b=3; delete from k;
insert into t values (1,'a',1),(2,'b',2) on conflict (id) do update set a='c'; insert into t values (1,'a',1),(3,'it''s',2) on conflict (id) do update set a='c';
create table pa(a int, b text) partition by list(a); create table pa1 partition of pa for values in (1); create table pa2 partition of pa for values in (2); insert into pa values (1,'x'),(2,'y'); alter table pa1 replica identity full; update pa set a=2 where a=1; truncate pa;
create table c1(a int primary key); create table c2(a int primary key, r int references c1 on delete cascade on update cascade); insert into c1 values (1),(2); insert into c2 values (1,1),(2,2); update c1 set a=10 where a=1; delete from c1;
create temp table tt(a int); insert into tt values (1); create unlogged table ul(a int); insert into ul values (1); create materialized view mv as select 1 a; refresh materialized view mv;
create table au as select g a from generate_series(1,2) g; alter table au add column z int default 5; alter table au alter column a type text;
create sequence sq; select nextval('sq');
merge into t using (values (1,'m'),(9,'n')) v(i,x) on t.id=v.i when matched then update set a=v.x when not matched then insert values (v.i,v.x,0);
copy t from stdin;
50	cp	1
51	cq	2
\.
begin; update t set a='1' where id=50; update t set a='2' where id=50; commit;
do $$ begin insert into t values (60); begin insert into t values (61); raise exception 'x'; exception when others then insert into t values (62); end; end $$;
select count(*)>5 from pg_logical_slot_peek_changes('s1',null,2);
select count(*) from pg_logical_slot_peek_changes('s1',null,1);
select data from pg_logical_slot_peek_changes('s1',null,null,'include-xids','0');
select count(distinct xid::text) from pg_logical_slot_peek_changes('s1',null,null);
select bool_and(lsn>='0/0') , count(*) from pg_logical_slot_get_changes('s1',null,null,'include-xids','0','skip-empty-xacts','1');
select count(*) from pg_logical_slot_get_changes('s1',null,null);
insert into t values (70); insert into t values (71);
select slot_name, end_lsn = pg_current_wal_lsn() from pg_replication_slot_advance('s1', pg_current_wal_lsn());
select count(*) from pg_logical_slot_get_changes('s1',null,null);
begin; select pg_logical_emit_message(true,'p','hi') is not null, pg_logical_emit_message(false,'p','hey'::bytea) is not null; commit;
select data from pg_logical_slot_peek_changes('s1',null,null,'include-xids','0');
select pg_drop_replication_slot('s1'); 
select count(*) from pg_replication_slots;
