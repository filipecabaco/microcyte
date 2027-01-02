-- What programs that look at a schema ask for: PostgREST, for one.
create table shape_a(id int primary key, n varchar(5), c char(3), m numeric(6,2), t timestamp(3), b bit(4), i interval, x text, d date);
create domain shape_d as varchar(7); create table shape_b(a int references shape_a, d shape_d);
create view shape_v as select id as "i d", n from shape_a; create view shape_w as select count(*) n from shape_a; create view shape_z as select 1 as one, x from (select x from shape_a) s;
create view shape_o as select id + 1 as n from shape_a;
select array_agg(row(1, 'a', null, 2.5) order by 1); select array_agg((x, y)) from (values (1, 'a b'), (2, null)) v(x, y); select coalesce(array_agg(row(1, 2)), '{}'); select array_agg(row(row(1, 'x'), true));
select count(row(1, 2)); select to_jsonb(array_agg(row(1, 'a'))); select (array_agg(row(1, 'z')))[1]; select array_length(array_agg(row(1, 2)), 1); select pg_typeof(array_agg(row(1))); select array_agg(row()) ;
select row(1, 'a b', null)::text, row(1, 2); select s from (select row(1, 'q') s) z; select '{"(1,2)"}'::record[]; select row(1, 2.50, true, '2020-01-01'::date);
select array_agg(row(1)) is null, array_agg(row(1)) filter (where false) is null; select array_agg(distinct row(1, 2));
select relname, pg_relation_is_updatable(oid::regclass, true), pg_relation_is_updatable(oid, false) from pg_class where relname like 'shape\__' order by 1;
select pg_is_other_temp_schema(2200), pg_my_temp_schema();
select a.attname, information_schema._pg_truetypid(a.*, t.*)::regtype, information_schema._pg_truetypmod(a.*, t.*) from pg_attribute a join pg_type t on t.oid = a.atttypid where attrelid = 'shape_b'::regclass and attnum > 0 order by attnum;
select a.attname, information_schema._pg_char_max_length(atttypid, atttypmod), information_schema._pg_char_octet_length(atttypid, atttypmod), information_schema._pg_numeric_precision(atttypid, atttypmod), information_schema._pg_numeric_precision_radix(atttypid, atttypmod), information_schema._pg_numeric_scale(atttypid, atttypmod), information_schema._pg_datetime_precision(atttypid, atttypmod) from pg_attribute a where attrelid = 'shape_a'::regclass and attnum > 0 order by attnum;
select c.relname, m[1], m[2]::oid::regclass, m[3] from pg_class c join pg_rewrite r on r.ev_class = c.oid, regexp_matches(ev_action::text, ':resno (\d+) [^}]*:resorigtbl (\d+) :resorigcol (\d+)', 'g') m where c.relname in ('shape_o', 'shape_v', 'shape_w') order by 1, 2;
-- SET SCHEMA
set schema 'a b'; show search_path; set schema ''; show search_path; begin; set local schema 'Ab'; show search_path; rollback; set session schema 'public'; show search_path;
set schema x; set schema to 'x'; set schema default; set schema 'a','b'; set schema 'we"ird'; show search_path; reset search_path;
-- Settings
select name, context, vartype, min_val, max_val, enumvals from pg_settings where name in ('work_mem', 'log_min_messages', 'geqo', 'statement_timeout', 'TimeZone', 'seq_page_cost', 'transaction_isolation', 'DateStyle', 'search_path', 'log_lock_waits', 'port', 'client_min_messages', 'IntervalStyle', 'default_transaction_read_only') order by name;
create role shape_r; grant set on parameter log_min_messages to shape_r; grant set on parameter log_min_messages, work_mem to shape_r, public; grant select on parameter work_mem to shape_r; grant set on parameter nix to shape_r; grant set on parameter my.thing to shape_r;
select has_parameter_privilege('shape_r', 'log_min_messages', 'set'), has_parameter_privilege('shape_r', 'log_min_messages', 'alter system'), has_parameter_privilege('work_mem', 'set'), has_parameter_privilege('shape_r', 'work_mem', 'set, alter system'), has_parameter_privilege('shape_r', 'work_mem', 'x'), has_parameter_privilege('shape_r', 'nix', 'set');
select has_parameter_privilege('shape_r', 'work_mem', 'set'), has_parameter_privilege('shape_r', 'work_mem', 'alter system'), has_parameter_privilege('nobody_here', 'work_mem', 'set');
set role shape_r; grant set on parameter log_statement to shape_r; reset role;
drop view shape_v, shape_w, shape_z, shape_o; drop table shape_b, shape_a; drop domain shape_d;
revoke set on parameter log_min_messages, work_mem from shape_r, public; revoke set on parameter my.thing from shape_r; drop role shape_r;
