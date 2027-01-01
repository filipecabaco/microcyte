-- Who may do what: roles, owners, GRANT and REVOKE, and policies on rows.
\pset null '-'
select current_user = session_user as same;
create role r_ann login;
create role r_bob login;
create role r_team;
create role r_ann;
create role pg_mine;
create role "none";
grant r_team to r_ann;
grant r_team to r_ann;
grant r_ann to r_team;
grant r_team to nobody_here;
select rolname, rolsuper, rolinherit, rolcreaterole, rolcreatedb, rolcanlogin from pg_roles where rolname like 'r\_%' order by 1;
select r.rolname, m.rolname, a.admin_option, a.inherit_option, a.set_option from pg_auth_members a join pg_roles r on r.oid = a.roleid join pg_roles m on m.oid = a.member where r.rolname like 'r\_%' order by 1, 2;
select pg_has_role('r_ann', 'r_team', 'member'), pg_has_role('r_bob', 'r_team', 'member'), pg_has_role('r_ann', 'r_team', 'usage'), pg_has_role('r_ann', 'nobody_here', 'usage');

create table notes (id int primary key, who text, body text, secret text);
insert into notes values (1, 'r_ann', 'one', 's1'), (2, 'r_bob', 'two', 's2'), (3, 'r_team', 'three', 's3');
create sequence s;
create function twice(n int) returns int language sql as 'select n * 2';
create view short as select id, who from notes;

set role r_ann;
select current_user, session_user = current_user as same;
select * from notes;
insert into notes values (4, 'x', 'y', 'z');
update notes set body = 'x';
delete from notes;
truncate notes;
select * from short;
select nextval('s');
select currval('s');
select twice(4);
create table mine (id int);
drop table notes;
alter table notes add column x int;
create index on notes (who);
create schema ann;
create role r_x;
drop role r_bob;
reset role;

grant select on notes to r_ann;
grant insert, update on table notes to r_ann with grant option;
grant usage on sequence s to r_ann;
\dp notes
\dp s
set role r_ann;
select id, who from notes order by id;
select nextval('s'), currval('s');
select setval('s', 10);
insert into notes values (4, 'r_ann', 'four', 's4');
update notes set body = 'x' where id = 4;
delete from notes where id = 4;
grant insert on notes to r_bob;
grant select on notes to r_bob;
grant select, insert on notes to r_bob;
grant delete on notes to r_bob;
set role r_bob;
set role r_team;
select current_user;
reset role;
\dp notes
revoke insert on notes from r_ann;
revoke grant option for insert on notes from r_ann;
revoke insert on notes from r_ann cascade;
\dp notes
revoke all on notes from r_ann, r_bob;
\dp notes

-- Only some columns.
grant select (id, who), update (body) on notes to r_bob;
\dp notes
set role r_bob;
select id, who from notes order by id;
select secret from notes;
select * from notes;
select count(*) from notes;
select id from notes where secret = 's1';
select id from notes order by body;
update notes set body = 'b' where id = 2;
update notes set body = 'b' || body where id = 2;
update notes set who = 'b';
update notes set body = 'c' returning body;
reset role;
select grantee, column_name, privilege_type from information_schema.column_privileges where table_name = 'notes' and grantee = 'r_bob' order by 1, 2, 3;
select grantee, privilege_type, is_grantable from information_schema.role_table_grants where table_name = 'notes' and grantee like 'r\_%' order by 1, 2;
select has_table_privilege('r_bob', 'notes', 'select'), has_any_column_privilege('r_bob', 'notes', 'select'), has_column_privilege('r_bob', 'notes', 'id', 'select'), has_column_privilege('r_bob', 'notes', 'secret', 'select');
select has_table_privilege('r_bob', 'notes', 'fly');
select has_table_privilege('r_bob', 'nothing', 'select');
revoke all on notes from r_bob;
select has_column_privilege('r_bob', 'notes', 'id', 'select');

-- A view reads with the rights of its owner.
grant select on short to r_bob;
set role r_bob;
select * from short order by id;
select * from notes;
reset role;
alter view short set (security_invoker = true);
set role r_bob;
select * from short order by id;
reset role;
alter view short reset (security_invoker);

-- Functions.
revoke execute on function twice(int) from public;
\df+ twice
set role r_bob;
select twice(2);
reset role;
grant execute on function twice to r_bob;
set role r_bob;
select twice(2);
reset role;
create function peek(i int) returns text language sql security definer as 'select body from notes where id = i';
create function peek2(i int) returns text language plpgsql security definer as $$ begin return current_user || ':' || (select body from notes where id = i); end $$;
create function peek3(i int) returns text language plpgsql as $$ begin return (select body from notes where id = i); end $$;
set role r_bob;
select peek(1);
select peek2(1) like 'r_bob%' as mine;
select peek3(1);
select current_user;
reset role;

-- Schemas.
create schema room;
create table room.t (id int);
insert into room.t values (1);
grant select on room.t to r_bob;
set role r_bob;
select * from room.t;
reset role;
grant usage on schema room to r_bob;
set role r_bob;
select * from room.t;
create table room.u (id int);
reset role;
grant create on schema room to r_bob;
\dn+ room
set role r_bob;
create table room.u (id int);
insert into room.u values (5);
\d room.u
drop table room.t;
alter table room.u add column name text;
alter table room.u owner to r_ann;
reset role;
select tableowner from pg_tables where tablename = 'u';
set role r_ann;
select * from room.u;
reset role;
grant select on all tables in schema room to r_ann;
grant usage on schema room to r_ann;
set role r_ann;
select * from room.u;
select * from room.t;
reset role;
revoke select on all tables in schema room from r_ann;
\dp room.*

-- Owners.
alter table notes owner to r_ann;
select tableowner from pg_tables where tablename = 'notes';
set role r_ann;
select count(*) from notes;
alter table notes add column extra int;
alter table notes drop column extra;
alter table notes owner to r_bob;
alter table notes owner to r_team;
grant all on notes to public;
\dp notes
revoke all on notes from public;
revoke select on notes from r_ann;
\dp notes
select count(*) from notes;
grant select on notes to r_ann;
reset role;
drop role r_ann;
drop role r_team;
drop role r_bob;

-- Everything in a schema from now on.
alter default privileges in schema room grant select on tables to r_ann;
alter default privileges grant execute on functions to r_ann;
alter default privileges revoke execute on functions from public;
\ddp
create table room.later (id int);
create function room.f() returns int language sql as 'select 1';
\dp room.later
select proacl::text like '%=X%' as said from pg_proc where proname = 'f';
alter default privileges in schema room revoke select on tables from r_ann;
alter default privileges revoke execute on functions from r_ann;
alter default privileges grant execute on functions to public;
\ddp
alter default privileges in schema nothing grant select on tables to r_ann;
alter default privileges in schema room grant select on schemas to r_ann;
alter default privileges grant usage on tables to r_ann;

-- In a transaction, and undone.
begin;
create role r_gone;
grant select on notes to r_gone;
set role r_gone;
select count(*) from notes;
rollback;
select current_user = session_user as same;
select count(*) from pg_roles where rolname = 'r_gone';
\dp notes
begin;
savepoint a;
grant select on notes to r_bob;
rollback to a;
set local role r_bob;
select count(*) from notes;
rollback;

-- Wrong ones.
grant fly on notes to r_bob;
grant usage on notes to r_bob;
grant execute on table notes to r_bob;
grant select on nothing to r_bob;
grant select on notes to nobody_here;
grant select (nothing) on notes to r_bob;
grant select on schema room to r_bob;
grant select on function twice(int) to r_bob;
grant usage on schema nothing to r_bob;
grant execute on function nothing(int) to r_bob;
revoke select on notes from nobody_here;
set role nobody_here;
grant select on notes to public with grant option;
grant usage on type int4 to r_bob;
grant usage on language plpgsql to r_bob;

-- Rows.
create table rows_ (id int primary key, who text default current_user, body text);
insert into rows_ (id, who, body) values (1, 'r_ann', 'a'), (2, 'r_bob', 'b'), (3, 'r_ann', 'c'), (4, 'r_bob', 'd');
grant all on rows_ to r_ann, r_bob;
alter table rows_ enable row level security;
select count(*) from rows_;
set role r_ann;
select count(*) from rows_;
insert into rows_ values (5, 'r_ann', 'e');
update rows_ set body = 'x';
delete from rows_;
reset role;
create policy own on rows_ using (who = current_user);
create policy own on rows_ using (who = current_user);
\d rows_
set role r_ann;
select * from rows_ order by id;
insert into rows_ values (5, 'r_ann', 'e');
insert into rows_ values (6, 'r_bob', 'e');
insert into rows_ values (2, 'r_ann', 'e') on conflict (id) do nothing;
insert into rows_ values (2, 'r_ann', 'e') on conflict (id) do update set body = 'q';
insert into rows_ values (1, 'r_ann', 'e') on conflict (id) do update set body = 'q' returning *;
update rows_ set body = 'new' returning id;
update rows_ set who = 'r_bob' where id = 1;
delete from rows_ where id in (2, 3) returning id;
set role r_bob;
select * from rows_ order by id;
reset role;
drop policy own on rows_;
create policy see on rows_ for select using (true);
create policy put on rows_ for insert to r_ann with check (id > 10);
create policy change on rows_ for update to r_ann using (who = current_user) with check (body <> 'bad');
create policy small on rows_ as restrictive for select using (id < 100);
create policy wrong on rows_ for insert using (true);
create policy wrong on rows_ for select with check (true);
create policy wrong on rows_ to nobody_here using (true);
create policy wrong on rows_ using (nothing = 1);
create policy wrong on rows_ using (id);
create policy wrong on nothing using (true);
select policyname, permissive, roles, cmd, qual, with_check from pg_policies where tablename = 'rows_' order by 1;
\d rows_
set role r_ann;
insert into rows_ values (7, 'r_ann', 'e');
insert into rows_ values (11, 'r_bob', 'e');
insert into rows_ values (111, 'r_ann', 'big');
insert into rows_ values (112, 'r_ann', 'big') returning id;
select * from rows_ order by id;
update rows_ set body = 'bad' where id = 1;
update rows_ set body = 'good';
delete from rows_;
set role r_bob;
insert into rows_ values (12, 'r_bob', 'e');
update rows_ set body = 'z';
select r.id, n.id from rows_ r join rows_ n on n.id = r.id + 1 order by 1;
reset role;
alter policy see on rows_ using (id > 1);
alter policy see on rows_ rename to seen;
alter policy seen on rows_ to r_bob;
alter policy see on rows_ using (true);
alter policy put on rows_ using (true);
set role r_ann;
select count(*) from rows_;
set role r_bob;
select id from rows_ order by 1;
reset role;
alter table rows_ owner to r_ann;
set role r_ann;
select count(*) from rows_;
reset role;
alter table rows_ force row level security;
set role r_ann;
select count(*) from rows_;
reset role;
select relrowsecurity, relforcerowsecurity from pg_class where relname = 'rows_';
alter table rows_ no force row level security;
alter table rows_ disable row level security;
\d rows_
alter table rows_ drop column who;
alter table rows_ drop column who cascade;
drop policy change on rows_;
drop policy if exists change on rows_;
drop policy change on rows_;
drop policy if exists x on nothing;
\d rows_

-- Everything of a role.
create table for_bob (id int);
alter table for_bob owner to r_bob;
reassign owned by r_bob to r_team;
select tableowner from pg_tables where tablename = 'for_bob';
drop owned by r_team;
select count(*) from pg_tables where tablename = 'for_bob';
drop owned by r_bob;
drop owned by r_ann cascade;
drop role r_bob;
drop role r_ann, r_team;
drop role r_ann;
drop role if exists r_ann;
select count(*) from pg_roles where rolname like 'r\_%';
select count(*) from pg_auth_members m where not exists (select from pg_roles r where r.oid = m.member);
