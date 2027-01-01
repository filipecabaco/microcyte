\set VERBOSITY verbose
create domain d1 as int not null; create domain d2 as int constraint nn not null check (value > 0); create domain d3 int;
select contypid::regtype, conname, contype, convalidated, pg_get_constraintdef(oid) from pg_constraint where contypid <> 0 and contypid in ('d1'::regtype,'d2'::regtype,'d3'::regtype) order by 1,2;
\dD
alter domain d3 add constraint mine not null; alter domain d3 add constraint other not null; alter domain d3 add not null; alter domain d3 set not null;
select conname, contype from pg_constraint where contypid = 'd3'::regtype; select null::d3;
alter domain d3 rename constraint mine to yours; comment on constraint yours on domain d3 is 'hey'; select obj_description(oid, 'pg_constraint') from pg_constraint where contypid = 'd3'::regtype;
alter domain d3 drop constraint yours; select null::d3; alter domain d3 drop not null; alter domain d3 set not null; select conname, contype from pg_constraint where contypid = 'd3'::regtype;
alter domain d3 drop not null; alter domain d3 drop not null; select conname from pg_constraint where contypid = 'd3'::regtype; alter domain d1 drop constraint if exists nope; alter domain d1 drop constraint nope;
create table td (a d3); insert into td values (null); alter domain d3 add constraint x not null; alter domain d3 add constraint x not null not valid; alter domain d3 set not null; delete from td; alter domain d3 add not null; insert into td values (null);
create domain d4 int not null not null; create domain d5 int not null null; create domain d6 int constraint a not null constraint a check (value > 1); create domain d7 int constraint a check (value > 1) not null; create domain d8 int constraint d8_not_null check (value > 1) not null; create domain d9 int not null no inherit; create domain d10 int not null deferrable;
select contypid::regtype, conname, contype from pg_constraint where contypid <> 0 and contypid in (select oid from pg_type where typname ~ '^d[4-9]') order by 1,2;
alter domain d7 add constraint a not null; alter domain d2 add constraint nn check (value < 100); alter domain d2 validate constraint nn; alter domain d2 rename constraint nn to d2_check; alter domain d2 rename constraint nope to x; 
select * from information_schema.domain_constraints where domain_name ~ '^d[0-9]' order by 6, 3; select constraint_name, check_clause from information_schema.check_constraints where constraint_name ~ 'd|n' and constraint_schema = 'public' order by 1;
alter domain d1 rename to dd1; select conname from pg_constraint where contypid = 'dd1'::regtype; create domain dn as d2; select conname from pg_constraint where contypid = 'dn'::regtype; select null::dn; select typnotnull from pg_type where typname in ('dn', 'd3', 'dd1') order by typname;
