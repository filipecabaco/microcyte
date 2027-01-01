-- NOT NULL constraints with names of their own, tables of a type, and what is enforced.
create table t (a int constraint a_there not null, b int not null, c int, d int, constraint c_there not null c, primary key (d));
\d+ t
insert into t values (null, 1, 1, 1); insert into t values (1, 1, null, 1); insert into t values (1, 1, 1, null); insert into t values (1, 1, 1, 1);
select conname, contype, conkey, convalidated, connoinherit, conislocal, pg_get_constraintdef(oid) from pg_constraint where conrelid = 't'::regclass order by 1;
alter table t alter c drop not null; select conname from pg_constraint where conrelid = 't'::regclass order by 1; alter table t alter c set not null; select conname from pg_constraint where conrelid = 't'::regclass order by 1;
alter table t drop constraint a_there; insert into t values (null, 2, 2, 2); alter table t add constraint a_is not null a; alter table t add constraint a_is not null a not valid; \d+ t
insert into t values (null, 3, 3, 3); alter table t validate constraint a_is; update t set a = 0 where a is null; alter table t validate constraint a_is; \d+ t
alter table t add constraint a_is not null a; alter table t add constraint a_other not null a; alter table t add constraint b_is not null b; alter table t add not null b; alter table t add constraint x not null nope;
alter table t add not null c no inherit; alter table t alter constraint a_is no inherit; alter table t alter constraint a_is inherit; alter table t alter constraint nope inherit; alter table t alter constraint t_pkey inherit;
alter table t rename constraint a_is to a_now; comment on constraint a_now on t is 'about'; \d+ t
alter table t drop constraint t_pkey; \d+ t
alter table t drop constraint t_d_not_null; alter table t drop constraint nope; alter table t drop constraint if exists nope; alter table t drop constraint b_is; \d t
create table bad (a int constraint x not null constraint y not null); create table bad (a int not null null); create table bad (a int, constraint x not null a, constraint y not null a); create table bad (a int constraint x not null, constraint x not null a); drop table bad; create table bad (a int constraint x not null, b int constraint x not null); create table bad (a int constraint x not null, check (a > 0), constraint x check (a > 1));
create table ni (a int not null no inherit, b int, constraint bn not null b no inherit); \d+ ni
create table nik () inherits (ni); \d+ nik
create table par (a int constraint pa not null, b int); create table kid () inherits (par); \d+ kid
alter table kid drop constraint pa; alter table par alter constraint pa no inherit; alter table par drop constraint pa; \d+ kid
create table l (like t including all); \d+ l
alter table t rename column c to cc; select conname from pg_constraint where conrelid = 't'::regclass order by 1; alter table t rename to t2; alter table t2 drop column cc; \d+ t2
create type cx as (r int, i text); create table tt of cx; \d tt
create table tt2 of cx (r with options primary key, i default 'x', constraint q check (r > 0)); \d tt2
insert into tt2 values (1); select * from tt2; alter table tt2 add column z int; alter table tt2 drop column i; alter table tt2 alter column i type int; alter table tt2 rename column i to j; create table bad of nope; create table bad of int; create table bad of cx (z with options primary key); create table if not exists tt of cx;
select relname, reloftype::regtype from pg_class where relname like 'tt%' order by 1;
alter type cx add attribute z int; alter type cx add attribute z int cascade; \d tt2
alter type cx rename attribute z to zz; alter type cx rename attribute z to zz cascade; alter type cx drop attribute zz cascade; alter type cx alter attribute i type varchar cascade; \d tt2
drop type cx; alter table tt not of; alter table tt not of; alter table tt add column q int; alter table tt of cx; alter table tt drop column q; alter table tt of cx; \d tt
create table other (r int, i int); alter table other of cx; create table short (r int); alter table short of cx; create table turned (i varchar, r int); alter table turned of cx;
drop type cx cascade; \d
create table p (id int primary key); create table f (id int references p, n int check (n > 0)); insert into p values (1);
alter table f alter constraint f_id_fkey not enforced; insert into f values (9, 1); \d f
alter table f alter constraint f_id_fkey enforced; delete from f; alter table f alter constraint f_id_fkey enforced; \d f
insert into f values (9, 1); alter table f alter constraint f_n_check not enforced; insert into f values (1, 0); alter table f alter constraint f_n_check enforced; delete from f; alter table f alter constraint f_n_check enforced; \d f
alter table f alter constraint p_pkey enforced; alter table p alter constraint p_pkey not enforced; alter table f alter constraint f_id_fkey deferrable not enforced; \d f
create table q (a int, b int, c int not null no inherit); insert into q values (null, 1, 1);
alter table q add constraint qa not null a not valid; alter table q alter a set not null; alter table q add not null a; update q set a = 1; alter table q alter a set not null; alter table q alter c set not null; select conname, convalidated, connoinherit from pg_constraint where conrelid = 'q'::regclass order by 1;
create table qk (a int not null, z int constraint zz not null) inherits (q); select conname, conislocal, coninhcount from pg_constraint where conrelid = 'qk'::regclass order by 1;
alter table q alter a drop not null; select conname, conislocal, coninhcount from pg_constraint where conrelid = 'qk'::regclass order by 1;
alter table q alter b set not null; alter table qk rename constraint q_b_not_null to x; alter table q rename constraint q_b_not_null to x; select conname, conislocal, coninhcount from pg_constraint where conrelid = 'qk'::regclass order by 1;
alter table q alter b drop not null; select conname, conislocal, coninhcount from pg_constraint where conrelid = 'qk'::regclass order by 1;
create table m (id int primary key, b int not null) partition by range (id); create table m1 partition of m for values from (1) to (10); create table m2 (id int not null, b int constraint mb not null); alter table m attach partition m2 for values from (10) to (20); select conrelid::regclass, conname, conislocal, coninhcount from pg_constraint where conrelid in ('m'::regclass, 'm1'::regclass, 'm2'::regclass) and contype = 'n' order by 1, 2;
alter table m1 drop constraint m_b_not_null; alter table m1 alter b drop not null; alter table only m alter b drop not null; alter table m drop constraint m_b_not_null; alter table m drop constraint m_id_not_null; \d m2
create table s (id int generated always as identity, k serial, w int primary key null); create table s (id int generated always as identity, k serial, w int primary key); alter table s drop constraint s_id_not_null; alter table s drop constraint s_k_not_null; alter table s drop constraint s_w_not_null; \d+ s
create table z (b int not null); alter table z rename to z1; create table z (b int not null, check (b > 0)); select conname from pg_constraint where conrelid = 'z'::regclass order by 1;
create table z1k (b int) inherits (z1); create table w (b int constraint wb not null); alter table w inherit z1; select conrelid::regclass, conname, conislocal, coninhcount from pg_constraint where conrelid in ('z1k'::regclass, 'w'::regclass) order by 1, 2; alter table w no inherit z1; select conrelid::regclass, conname, conislocal, coninhcount from pg_constraint where conrelid in ('z1k'::regclass, 'w'::regclass) order by 1, 2;
alter table z1k alter constraint z_b_not_null no inherit; alter table z1 alter constraint z_b_not_null no inherit; alter table z1k alter b drop not null; alter table z1 alter constraint z_b_not_null inherit; select conrelid::regclass, conname, conislocal, coninhcount from pg_constraint where conrelid in ('z1k'::regclass, 'z1'::regclass) order by 1, 2;
select constraint_name, constraint_type from information_schema.table_constraints where table_name in ('q', 'z') order by 1; select constraint_name, check_clause from information_schema.check_constraints where constraint_schema = 'public' order by 1;
alter table z1 add column n int constraint nn not null no inherit; alter table z1 add column n2 int constraint nn not null; alter table z1 add column n2 int not null; insert into z1 values (1, 1, 1); alter table z1 add column n3 int not null; \d+ z1
alter table z add constraint u unique (b), add constraint u not null b; alter table z add constraint z_b_check not null b; alter table z drop constraint z_b_not_null1; alter table z add constraint z_b_check not null b;
create table lk (like z1); create table lk2 (like z1, like q including all); \d+ lk
create type ty as (a int, b text); create table yt of ty (a not null, unique (b)); alter table yt set schema public; create table yt2 of ty (b primary key, b default 'x'); create table yt2 (like yt) inherits (yt); create temp table yt3 of ty; \d yt3
\d yt
create table yt4 of yt; alter type ty add attribute c int cascade, drop attribute b cascade; \d yt
drop type ty; drop table yt, yt3; drop type ty;
