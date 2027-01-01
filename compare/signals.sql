-- LISTEN, NOTIFY and pg_notify, all with one connection.
listen ch; notify ch; notify ch, 'hello'; notify other, 'nobody';
select pg_notify('ch', 'from a function'); select * from pg_listening_channels();
begin; notify ch, 'a'; notify ch, 'a'; notify ch, 'b'; select 1 as before; commit;
begin; notify ch, 'never'; rollback;
begin; listen gone; rollback; select * from pg_listening_channels();
begin; savepoint s; notify ch, 'undone'; listen x; rollback to s; notify ch, 'kept'; commit; select * from pg_listening_channels();
begin; listen late; notify late, 'heard'; commit;
create table t(a int);
create function tf() returns trigger language plpgsql as $$ begin perform pg_notify('ch', row_to_json(new)::text); return new; end $$;
create trigger tt after insert on t for each row execute function tf(); insert into t values (1), (2), (1);
do $$ begin notify ch, 'block'; perform pg_notify('ch', 'x' || 1); begin notify ch, 'caught'; raise 'x'; exception when others then null; end; end $$;
do $$ begin execute 'notify ch, ''dynamic'''; listen y; end $$; select * from pg_listening_channels() order by 1;
create function sf() returns void language sql as $$ notify ch, 'sql'; select pg_notify('ch', 'sql too') $$; select sf();
create procedure p() language plpgsql as $$ begin notify ch, 'one'; commit; notify ch, 'two'; rollback; notify ch, 'three'; end $$; call p();
create table u(a int); create rule r as on insert to u do also notify ch, 'rule'; create rule r2 as on delete to u do instead notify "Odd one"; insert into u values (1), (2); delete from u; \d u
select pg_get_ruledef(oid, true), pg_get_ruledef(oid) from pg_rewrite where rulename in ('r', 'r2') order by rulename;
create rule r3 as on update to u where old.a > 1 do also notify ch;
create rule r4 as on update to u do also (notify ch, 'q'; delete from t); update u set a = 1; select count(*) from t; select pg_get_ruledef(oid, true) from pg_rewrite where rulename = 'r4';
unlisten ch; notify ch, 'silence'; select * from pg_listening_channels() order by 1; unlisten *; select * from pg_listening_channels();
select pg_notify('', 'x'); select pg_notify(null, 'x'); select pg_notify('ch', null); select pg_notify(repeat('c', 64), 'x'); select pg_notify('ch', repeat('x', 8000)); select pg_notification_queue_usage();
listen ch; insert into t values (9), (1 / 0); discard all; notify ch; select * from pg_listening_channels();
listen "Case"; notify Case; notify "Case", 'it''s'; unlisten *;
notify ch, 5; listen; notify ch 'x'; notify;
drop table t, u; drop function tf, sf; drop procedure p;
