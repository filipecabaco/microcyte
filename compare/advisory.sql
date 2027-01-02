-- Advisory locks, what shows them, and the numbers of a table.
select length(repeat('a',70)::name), ('x' || repeat('é', 40))::name; prepare nm(name) as select length($1); execute nm('aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa');
begin; select pg_advisory_lock(5), pg_advisory_xact_lock(7,9), pg_advisory_lock_shared(-3), pg_try_advisory_lock_shared(5), pg_advisory_xact_lock_shared(1,-2), pg_try_advisory_xact_lock_shared(8);
select locktype, classid, objid, objsubid, mode, granted, pid = pg_backend_pid() from pg_locks where locktype='advisory' order by 2,3,4,5; commit;
select locktype, classid, objid, objsubid, mode, granted from pg_locks where locktype='advisory' order by 2,3,4,5;
select pg_advisory_unlock(5), pg_advisory_unlock_shared(5), pg_advisory_unlock(5), pg_advisory_unlock_shared(-3), pg_advisory_unlock_shared(-3);
select count(*) from pg_locks where locktype='advisory';
create table ps85(a int primary key); insert into ps85 values (1),(2); select relname, schemaname, n_live_tup, last_vacuum, vacuum_count from pg_stat_user_tables where relname = 'ps85'; drop table ps85;
show autovacuum_naptime; select extract(epoch from current_setting('autovacuum_naptime')::interval); select name, setting, context from pg_settings where name like 'autovacuum%' order by 1; set autovacuum = off;
