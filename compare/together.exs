# Runs connections that wait for each other on microcyte and on a real Postgres and prints where they differ.
# It DROPS the databases `together_0` to `together_3` on both.
#
#   elixir compare/together.exs MICROCYTE_PORT POSTGRES_PORT USER [CASE...]
Mix.install([{:postgrex, "~> 0.22"}, {:jason, "~> 1.4"}])

defmodule Together do
  @lanes 4
  # Each step is {connection, sql}. A step that does not answer soon is "waiting", and its answer is taken with {connection, :answer}.
  @cases [
    {"savepoints", [
      a: "begin", a: "insert into sv values (1)", a: "savepoint s1", a: "insert into sv values (2)", a: "update sv set n = n + 10", a: "savepoint s2", a: "delete from sv",
      a: "select count(*) from sv", a: "rollback to s2", a: "select n from sv order by n", a: "rollback to savepoint s1", a: "select n from sv order by n", a: "savepoint s1", a: "insert into sv values (3)",
      a: "release s1", a: "rollback to s1", a: "select n from sv order by n", a: "insert into sv values (4)", a: "commit", a: "select n from sv order by n", b: "select n from sv order by n"]},
    {"an error and back", [
      a: "begin", a: "insert into sv values (5)", a: "savepoint x", a: "select 1/0", a: "select 1", a: "release x", a: "savepoint y", a: "rollback to nosuch", a: "rollback to x", a: "insert into sv values (6)", a: "commit", a: "select n from sv order by n"]},
    {"tables and savepoints", [
      a: "begin", a: "savepoint x", a: "create table sv2(id serial primary key, t text)", a: "insert into sv2(t) values ('a')", a: "alter table sv add column extra text default 'e'", a: "select * from sv order by n",
      a: "savepoint y", a: "drop table sv2", a: "alter table sv drop column extra", a: "truncate sv", a: "select count(*) from sv", a: "rollback to y", a: "select * from sv2", a: "select * from sv order by n",
      a: "rollback to x", a: "select * from sv2", a: "rollback to x", a: "select * from sv order by n", a: "create unique index svi on sv(n)", a: "insert into sv values (1)", a: "rollback to x", a: "insert into sv values (1)", a: "commit", a: "select n from sv order by n", b: "select * from sv2"]},
    {"a lock timeout set by the statement that waits", [
      a: "begin", a: "select pg_advisory_xact_lock(77)", b: "begin",
      b: "with s as materialized (select set_config('lock_timeout', '20ms', true) v), l as materialized (select pg_advisory_xact_lock(77), v from s) select true from l", b: "rollback", b: "show lock_timeout", a: "commit"]},
    {"a lock timeout that is caught", [
      a: "create table said(n serial, t text)", a: "begin", a: "update acc set n = 0 where id = 1",
      b: "do $$ declare n int := 0; begin set local lock_timeout = '100ms'; for i in 1..3 loop begin update acc set n = n + 1 where id = 1; exit; exception when lock_not_available then n := n + 1; insert into said(t) values (i || ' ' || sqlerrm); perform pg_sleep(0.05); end; end loop; insert into said(t) values ('n ' || n); end $$",
      b: :answer, b: "select t from said order by n", a: "rollback",
      a: "begin", a: "update acc set n = 0 where id = 1", b: "do $$ begin set local lock_timeout = '100ms'; begin update acc set n = 1 where id = 1; exception when division_by_zero then null; end; end $$", b: :answer,
      b: "do $$ begin set local lock_timeout = '2s'; begin update acc set n = n + 5 where id = 1; exception when lock_not_available then null; end; end $$", a: "rollback", b: :answer, a: "select n from acc order by id", a: "drop table said"]},
    {"rows that are kept while it waits for the next one", [
      a: "insert into acc values (3, 300)", a: "begin", a: "select id from acc where id = 2 for update", b: "begin", b: "select id from acc order by id for update", c: "select id from acc order by id for update skip locked", a: "commit", b: :answer,
      c: "select id from acc order by id for update skip locked", b: "commit", c: "select id from acc order by id for update skip locked",
      a: "begin", a: "select id from acc where id = 2 for update", b: "select id from acc order by id desc for update", c: "select id from acc order by id for update skip locked", a: "rollback", b: :answer, c: "select id from acc order by id for update skip locked"]},
    {"what it waits for", [
      a: "begin", a: "select pg_advisory_xact_lock(78)", a: "update acc set n = 1 where id = 1", a: "lock table sv", b: "set application_name = 'waits'", b: "select pg_advisory_lock(78)",
      c: "select wait_event_type, wait_event, state from pg_stat_activity where application_name = 'waits'", a: "rollback", b: :answer, b: "select pg_advisory_unlock(78)", a: "begin", a: "update acc set n = 1 where id = 1", a: "lock table sv", b: "update acc set n = 2 where id = 1",
      c: "select wait_event_type, wait_event, state from pg_stat_activity where application_name = 'waits'", a: "rollback", b: :answer, a: "begin", a: "lock table sv", b: "insert into sv values (1)",
      c: "select wait_event_type, wait_event, state from pg_stat_activity where application_name = 'waits'", a: "rollback", b: :answer]},
    {"savepoint before the first write", [
      a: "begin", a: "savepoint x", a: "insert into sv values (70)", a: "rollback to x", b: "insert into sv values (71)", a: "insert into sv values (72)", a: "commit", a: "select n from sv where n >= 70 order by n"]},
    {"outside of a transaction", [a: "savepoint x", a: "rollback to x", a: "release x", a: "set local application_name = 'z'", a: "show application_name", a: "lock table sv"]},
    {"settings", [
      a: "set application_name = 'one'", a: "begin", a: "set application_name = 'two'", a: "show application_name", a: "rollback", a: "show application_name",
      a: "begin", a: "set local application_name = 'three'", a: "show application_name", a: "commit", a: "show application_name",
      a: "begin", a: "set local application_name = 'four'", a: "set application_name = 'five'", a: "commit", a: "show application_name",
      a: "begin", a: "set application_name = 'six'", a: "savepoint x", a: "set application_name = 'seven'", a: "rollback to x", a: "show application_name", a: "commit", a: "show application_name",
      a: "begin", a: "set application_name = 'eight'", a: "set local application_name = 'nine'", a: "show application_name", a: "commit", a: "show application_name", a: "reset application_name",
      a: "select set_config('app.user', '7', true), current_setting('app.user')", a: "select current_setting('app.user', true)", a: "begin", a: "select set_config('app.user', '8', true)", a: "select current_setting('app.user')", a: "commit",
      a: "select current_setting('app.user', true) = ''", a: "select current_setting('app.none', true) is null", a: "select current_setting('app.none')", a: "set app.user = 'x'", a: "show app.user", a: "reset all", a: "select current_setting('app.user') = ''"]},
    {"isolation", [
      a: "begin isolation level serializable", a: "show transaction_isolation", a: "select sum(n) from acc", b: "select sum(n) from acc", a: "commit", a: "show transaction_isolation",
      a: "begin transaction isolation level repeatable read read only", a: "update acc set n = 1", a: "rollback", a: "begin", a: "select 1", a: "set transaction isolation level serializable", a: "rollback",
      a: "begin", a: "set transaction isolation level serializable", a: "show transaction_isolation", a: "rollback", a: "start transaction read only, isolation level read committed", a: "select id from acc for update", a: "rollback",
      a: "set session characteristics as transaction isolation level repeatable read", a: "show default_transaction_isolation", a: "show transaction_isolation", a: "reset default_transaction_isolation"]},
    {"for update", [
      a: "begin", a: "select n from acc where id = 1 for update", b: "begin", b: "select n from acc where id = 1 for update", b: "select 1", a: "update acc set n = n + 1 where id = 1", a: "commit", b: :answer,
      b: "update acc set n = n + 1 where id = 1", b: "commit", a: "select n from acc where id = 1", a: "begin", a: "select n from acc where id = 1 for no key update", b: "select n from acc where id = 1 for update nowait", a: "rollback",
      a: "select count(n) from acc group by id for update", a: "select n from acc union select 1 for update"]},
    {"a queue", [
      a: "insert into sv select generate_series(1, 6)", a: "begin", b: "begin", c: "begin",
      a: "select n from sv order by n for update skip locked limit 2", b: "select n from sv order by n limit 2 for update skip locked", c: "select n from sv order by n offset 1 limit 1 for update skip locked",
      a: "delete from sv where n in (1, 2)", b: "select n from sv order by n for update skip locked", a: "select n from sv order by n for update skip locked", a: "commit", c: "select count(*) from (select n from sv for update skip locked) s", c: "commit",
      b: "update sv set n = n + 100 where n in (3, 4)", a: "select n from sv order by n for update skip locked", b: "rollback", a: "select n from sv order by n for update skip locked"]},
    {"a queue in one statement", [
      a: "insert into acc select g, 0 from generate_series(3, 6) g", a: "begin", a: "update acc set n = -1 where id = (select id from acc where n >= 0 order by id for update skip locked limit 1) returning id",
      b: "select id from acc where n >= 0 order by id for update skip locked limit 1", a: "commit",
      b: "with j as (select id from acc where n >= 0 order by id limit 2 for update skip locked) update acc set n = -2 from j where acc.id = j.id returning acc.id", b: "with j as (select id from acc where n >= 0 order by id limit 2 for update skip locked) delete from acc using j where acc.id = j.id returning acc.id",
      a: "select * from acc order by id"]},
    {"a row that is kept", [
      a: "begin", a: "select id from acc where id = 1 for update skip locked", b: "begin", b: "select id from acc for update skip locked", b: "select id from acc where id = 1 for share nowait", b: "rollback",
      b: "update acc set n = 5 where id = 1", a: "update acc set n = n + 1 where id = 1", a: "commit", b: :answer, a: "select n from acc order by id",
      a: "begin", a: "select id from acc where id = 2 for update skip locked", b: "delete from acc where id = 2", a: "rollback", b: :answer, a: "select id from acc order by id",
      a: "begin", a: "select id from acc for update skip locked", b: "insert into acc values (1, 7) on conflict (id) do update set n = excluded.n", c: "insert into acc values (9, 9)", a: "commit", b: :answer, a: "select * from acc order by id",
      a: "begin", a: "select id from acc for update skip locked", b: "truncate acc", a: "commit", b: :answer, a: "select id from acc"]},
    {"how a row is kept", [
      a: "begin", a: "select id from acc where id = 1 for share skip locked", b: "begin", b: "select id from acc order by id for share skip locked", b: "select id from acc order by id for no key update skip locked", b: "select id from acc order by id for key share skip locked", a: "commit", b: "rollback",
      a: "begin", a: "select id from acc where id = 1 for no key update skip locked", b: "begin", b: "select id from acc order by id for share skip locked", b: "select id from acc order by id for key share skip locked", b: "select id from acc order by id for update skip locked", b: "rollback",
      b: "select id from acc where id = 1 for key share nowait", b: "select id from acc where id = 1 for share nowait", a: "rollback",
      a: "begin", a: "select id from acc where id = 1 for key share skip locked", b: "update acc set n = 3 where id = 1", b: "delete from acc where id = 1", a: "commit", b: :answer]},
    {"rows that are kept and savepoints", [
      a: "begin", a: "select id from acc where id = 1 for update skip locked", a: "savepoint x", a: "select id from acc where id = 2 for update skip locked", b: "select id from acc order by id for update skip locked", a: "rollback to x", b: "select id from acc order by id for update skip locked",
      a: "savepoint y", a: "select id from acc where id = 2 for update skip locked", a: "select 1/0", b: "select id from acc for update skip locked", a: "rollback to y", b: "select id from acc for update skip locked", a: "select 1/0", b: "select id from acc order by id for update skip locked", a: "rollback",
      a: "begin", a: "do $$ begin perform id from acc where id = 1 for update skip locked; begin perform id from acc where id = 2 for update skip locked; raise exception 'x'; exception when others then null; end; end $$", b: "select id from acc order by id for update skip locked", a: "commit"]},
    {"which tables are kept", [
      a: "insert into sv values (1), (2)", a: "begin", a: "select * from acc a join sv on sv.n = a.id where a.id = 1 for update of a skip locked", b: "select id from acc order by id for update skip locked", b: "select n from sv order by n for update skip locked", a: "rollback",
      a: "begin", a: "select * from acc natural join (select n from sv) s for update skip locked", a: "select a.*, sv.* from acc a, sv where sv.n = a.id and a.id = 2 for update skip locked", b: "select id from acc order by id for update skip locked", b: "select n from sv order by n for update skip locked", a: "rollback",
      a: "select * from acc a join sv on true for update of x", a: "select * from acc a join sv on true for update of acc", a: "select * from acc left join sv on sv.n = id for update", a: "select * from acc left join sv on sv.n = id order by id for update of acc", a: "select * from sv right join acc on sv.n = id for update of sv",
      a: "select * from acc left join (select * from sv) s on s.n = id for share", a: "select count(*) from acc for update", a: "select * from (select distinct id from acc) s for no key update", a: "select * from generate_series(1, 2) g for update", a: "select * from acc, generate_series(1, 2) g where id = 1 order by g for update of g",
      a: "select acc from acc order by id for update", a: "select s from (select * from acc) s order by id for update", a: "select * from acc order by id for key share of acc skip locked", a: "select id from acc order by id for share for update skip locked", a: "with w as (select * from acc) select * from w order by id for update", a: "values (1) for update"]},
    {"views whose rows are kept", [
      a: "create view sv_v as select id, n from acc where n > 0", a: "begin", a: "select id from sv_v where id = 1 for update skip locked", b: "select id from acc order by id for update skip locked", b: "select id from sv_v order by id for update skip locked", a: "rollback",
      a: "create materialized view sv_m as select 1 as x", a: "select * from sv_m for update", a: "drop materialized view sv_m", a: "drop view sv_v"]},
    {"who keeps the one that the other wants", [
      a: "begin", a: "select id from acc where id = 1 for update skip locked", b: "begin", b: "select id from acc where id = 2 for update skip locked", a: "update acc set n = 0 where id = 2", b: {:either, "update acc set n = 0 where id = 1"}, a: :either, a: "rollback", b: "rollback"]},
    {"two that keep and write", [
      a: "begin", a: "select id from acc where id = 1 for update skip locked", b: "begin", b: "select id from acc for update skip locked", b: "update acc set n = 8 where id = 1", a: "update acc set n = 9 where id = 1", a: "commit", b: :answer, b: "commit", a: "select n from acc order by id",
      a: "begin", a: "select id from acc where id = 1 for update skip locked", b: "begin isolation level repeatable read", b: "select id from acc order by id for update skip locked", b: "commit", a: "commit",
      a: "begin read only", a: "select id from acc for update skip locked", a: "rollback", a: "begin", a: "declare k cursor for select id from acc order by id for update skip locked", a: "fetch all from k", b: "select id from acc for update skip locked", a: "commit",
      a: "begin", a: "lock table acc in exclusive mode", b: "select id from acc order by id for update skip locked", a: "commit", b: :answer]},
    {"lock table", [a: "begin", a: "lock table acc in share update exclusive mode", b: "begin", b: "lock acc in share update exclusive mode nowait", b: "rollback", b: "begin", b: "lock acc in exclusive mode", a: "commit", b: :answer, b: "commit", a: "begin", a: "lock table nosuch", a: "rollback"]},
    {"two that write", [
      a: "begin", b: "begin", a: "update acc set n = 1 where id = 1", b: "update acc set n = 2 where id = 2", a: "insert into acc values (3, 3)", b: "insert into acc values (4, 4)", a: "insert into sv values (1)", b: "delete from acc where id = 2",
      a: "select * from acc order by id", b: "select * from acc order by id", c: "select * from acc order by id", b: "commit", a: "select * from acc order by id", c: "select * from acc order by id", a: "rollback", a: "select * from acc order by id", b: "select * from acc order by id"]},
    {"the same row", [
      a: "begin", a: "update acc set n = n + 1 where id = 1", b: "update acc set n = n * 2 where id = 1 returning *", a: "commit", b: :answer, a: "select * from acc order by id",
      a: "begin", a: "update acc set n = n + 1 where id = 1", b: "update acc set n = n * 2 where id = 1 returning *", a: "rollback", b: :answer,
      a: "begin", a: "delete from acc where id = 1", b: "update acc set n = 0 where id = 1", a: "commit", b: :answer, a: "select * from acc order by id",
      a: "begin", a: "delete from acc where id = 2", b: "delete from acc where id = 2", a: "rollback", b: :answer, a: "select * from acc order by id"]},
    {"a row that no longer fits", [
      a: "begin", a: "update acc set n = 5 where id = 1", b: "update acc set n = n + 1000 where n = 100", a: "commit", b: :answer, a: "select * from acc order by id",
      a: "begin", a: "update acc set n = 7 where id = 2", b: "delete from acc where n = 200 returning id", a: "commit", b: :answer, a: "select * from acc order by id"]},
    {"the same key", [
      a: "begin", a: "insert into acc values (7, 7)", b: "insert into acc values (7, 8)", a: "commit", b: :answer, a: "select * from acc order by id",
      a: "begin", a: "insert into acc values (8, 7)", b: "insert into acc values (8, 8)", a: "rollback", b: :answer, a: "select * from acc order by id",
      a: "begin", a: "delete from acc where id = 8", b: "insert into acc values (8, 9)", a: "commit", b: :answer, a: "select * from acc order by id",
      a: "begin", a: "delete from acc where id = 8", b: "insert into acc values (8, 10)", a: "rollback", b: :answer,
      a: "begin", a: "update acc set id = 9 where id = 8", b: "insert into acc values (8, 11)", c: "insert into acc values (9, 12)", a: "commit", b: :answer, c: :answer, a: "select * from acc order by id",
      a: "begin", a: "insert into acc values (20, 1)", a: "delete from acc where id = 20", b: "insert into acc values (20, 2)", a: "commit", a: "select * from acc order by id"]},
    {"on conflict", [
      a: "begin", a: "insert into acc values (7, 7)", b: "insert into acc values (7, 8) on conflict do nothing", a: "commit", b: :answer,
      a: "begin", a: "insert into acc values (8, 7)", b: "insert into acc values (8, 8) on conflict (id) do update set n = acc.n + excluded.n returning *", a: "commit", b: :answer, a: "select * from acc order by id",
      a: "begin", a: "insert into acc values (9, 7)", b: "insert into acc values (9, 8) on conflict (id) do update set n = acc.n + excluded.n returning *", a: "rollback", b: :answer,
      a: "begin", a: "update acc set n = n + 1 where id = 9", b: "insert into acc values (9, 1) on conflict (id) do update set n = acc.n + excluded.n returning *", a: "commit", b: :answer, a: "select * from acc order by id"]},
    {"parents and children", [
      a: "create table sv2(id int primary key, acc int references acc)", a: "begin", a: "insert into sv2 values (1, 1)", b: "update acc set n = 5 where id = 1", b: "delete from acc where id = 2", b: "delete from acc where id = 1", a: "commit", b: :answer, a: "select * from acc order by id",
      a: "insert into acc values (2, 2), (3, 3), (4, 4)", a: "begin", a: "delete from acc where id = 2", b: "insert into sv2 values (2, 2)", a: "commit", b: :answer,
      a: "begin", a: "delete from acc where id = 3", b: "insert into sv2 values (3, 3)", a: "rollback", b: :answer,
      a: "begin", a: "update acc set n = 9 where id = 4", b: "insert into sv2 values (4, 4)", a: "commit", a: "select * from sv2 order by id",
      a: "begin", a: "insert into sv2 values (5, 4)", b: "select * from acc where id = 4 for update", a: "rollback", b: :answer,
      a: "begin", a: "insert into sv2 values (5, 4)", b: "select * from acc where id = 4 for no key update", b: "select id from acc order by id for update skip locked", b: "update acc set id = 44 where id = 4", a: "rollback", b: :answer,
      a: "begin", a: "insert into acc values (50, 1)", b: "insert into sv2 values (6, 50)", a: "commit",
      a: "begin", a: "delete from sv2", b: "delete from acc where id = 1", a: "commit", b: :answer, a: "select * from acc order by id"]},
    {"children that go along", [
      a: "create table sv2(id int primary key, acc int references acc on delete cascade on update cascade)", a: "insert into sv2 values (1, 1), (2, 2), (3, 2)",
      a: "begin", a: "delete from sv2 where id = 1", b: "delete from acc where id = 1", a: "commit", b: :answer, a: "insert into acc values (1, 1)",
      a: "begin", a: "insert into sv2 values (4, 1)", b: "delete from acc where id = 1", a: "commit", b: :answer, a: "select * from sv2 order by id",
      a: "begin", a: "update sv2 set id = 30 where id = 3", b: "update acc set id = 22 where id = 2", a: "commit", b: :answer, a: "select * from sv2 order by id"]},
    {"a foreign key for the end", [
      a: "create table sv2(id int primary key, acc int references acc deferrable initially deferred)",
      a: "begin", a: "insert into sv2 values (1, 1)", b: "begin", b: "delete from acc where id = 1", a: "commit", b: "rollback", a: :answer, a: "select * from sv2",
      a: "begin", a: "insert into sv2 values (2, 2)", b: "begin", b: "delete from acc where id = 2", a: "commit", b: "commit", a: :answer, a: "select * from sv2",
      b: "begin", b: "delete from acc where id = 1", b: "rollback", a: "insert into acc values (3, 3)", b: "begin", b: "delete from acc where id = 3", a: "insert into sv2 values (3, 3)", b: "rollback", a: :answer, a: "select * from sv2 order by id"]},
    {"each has what the other wants", [
      a: "begin", a: "update acc set n = 1 where id = 1", b: "begin", b: "update acc set n = 2 where id = 2", a: "update acc set n = 1 where id = 2", b: {:either, "update acc set n = 2 where id = 1"}, a: :either, a: "rollback", b: "rollback", a: "select * from acc order by id"]},
    {"savepoints of two", [
      a: "begin", a: "savepoint x", b: "begin", b: "insert into acc values (5, 5)", b: "savepoint y", a: "insert into acc values (6, 6)", b: "insert into acc values (7, 7)", a: "rollback to x", b: "rollback to y", a: "insert into acc values (7, 70)", b: "insert into acc values (6, 60)",
      c: "select * from acc order by id", b: "commit", a: "select * from acc order by id", a: "savepoint z", a: "update acc set n = 0", b: "update acc set n = 1 where id = 1", a: "rollback to z", b: :answer, a: "commit", c: "select * from acc order by id"]},
    {"tables and rows at once", [
      a: "begin", a: "insert into acc values (5, 5)", b: "create table sv2(id serial primary key, t text)", b: "alter table sv add column t text", b: "insert into sv2(t) values ('b')", a: "select * from sv2", a: "insert into sv values (1, 'x')",
      b: "alter table acc add column t text", a: "commit", b: :answer, a: "select * from acc order by id",
      a: "begin", a: "create index acc_n on acc(n)", b: "insert into acc values (6, 6)", b: "select count(*) from sv", a: "commit", b: :answer, a: "select id from acc where n = 6",
      a: "begin", a: "savepoint x", a: "alter table sv2 add column u int", b: "insert into sv2(t) values ('c')", a: "rollback to x", b: :answer, a: "commit", a: "select * from sv2 order by id",
      a: "begin", a: "insert into sv values (9)", b: "truncate sv", a: "commit", b: :answer, a: "select * from sv", a: "begin", a: "insert into sv values (9)", b: "drop table sv", a: "commit", b: :answer, a: "select * from sv"]},
    {"two that make tables", [
      a: "begin", b: "begin", a: "insert into acc values (5, 5)", b: "insert into acc values (6, 6)", a: "create table sv2(id int)", b: "insert into acc values (7, 7)", a: "insert into sv2 values (1)", a: "commit", b: "create index acc_m on acc(n)", b: "commit", a: "select * from acc order by id", a: "select * from sv2"]},
    {"a new foreign key", [
      a: "create table sv2(id int primary key, acc int)", a: "insert into sv2 values (1, 1)", a: "begin", a: "delete from acc where id = 1", b: "alter table sv2 add foreign key (acc) references acc", a: "commit", b: :answer, a: "insert into acc values (1, 1)",
      a: "begin", a: "alter table sv2 add foreign key (acc) references acc", b: "delete from acc where id = 1", a: "commit", b: :answer]},
    {"numbers", [
      a: "create table sv2(id serial primary key, t text)", a: "begin", b: "begin", a: "insert into sv2(t) values ('a') returning id", b: "insert into sv2(t) values ('b') returning id", a: "insert into sv2(t) values ('c') returning id", a: "rollback", b: "insert into sv2(t) values ('d') returning id", b: "commit", a: "select * from sv2 order by id",
      a: "begin", a: "create table sv3(id int)", b: "insert into sv2(t) values ('e') returning id", a: "drop table sv3", a: "commit", a: "insert into sv2(t) values ('f') returning id",
      a: "begin", a: "alter sequence sv2_id_seq increment 10", b: "select nextval('sv2_id_seq')", a: "rollback", b: :answer, a: "select nextval('sv2_id_seq')"]},
    {"modes of tables", [
      a: "begin", a: "lock acc in share mode", b: "select count(*) from acc", b: "update acc set n = 1 where id = 1", a: "commit", b: :answer, a: "begin", a: "lock acc in row exclusive mode", b: "update acc set n = 2 where id = 1", b: "begin", b: "lock acc in share mode nowait", b: "rollback",
      b: "begin", b: "lock acc in row share mode nowait", b: "lock acc in row exclusive mode nowait", b: "lock acc in share update exclusive mode nowait", b: "rollback", a: "commit",
      a: "begin", a: "lock acc in exclusive mode", b: "select id from acc where id = 1 for share", a: "commit", b: :answer, a: "begin", a: "update acc set n = 4 where id = 2", b: "begin", b: "lock acc in share row exclusive mode", a: "commit", b: :answer, b: "commit",
      a: "begin", a: "update acc set n = 4 where id = 2", a: "select mode from pg_locks l join pg_class c on c.oid = l.relation where relname = 'acc' and mode <> 'AccessShareLock'", b: "select mode, granted from pg_locks l join pg_class c on c.oid = l.relation where relname = 'acc' order by 1", a: "rollback"]},
    {"rows and how they are wanted", [
      a: "begin", a: "update acc set n = 1 where id = 1", b: "select id from acc where id = 1 for key share", b: "select id from acc where id = 1 for share nowait", b: "select id from acc order by id for share skip locked", b: "select id from acc order by id for key share skip locked", b: "select id from acc where id = 1 for update", a: "commit", b: :answer,
      a: "begin", a: "delete from acc where id = 1", b: "select id from acc where id = 1 for key share", a: "rollback", b: :answer, a: "begin", a: "delete from acc where id = 1", b: "select * from acc order by id for update", a: "commit", b: :answer]},
    {"a queue of three", [
      a: "begin", a: "update acc set n = n + 1 where id = 1", b: "update acc set n = n * 2 where id = 1", c: "update acc set n = n - 7 where id = 1", a: "commit", b: :answer, c: :answer, a: "select n from acc where id = 1"]},
    {"a statement that waits keeps what it had", [
      a: "begin", a: "update acc set n = 1 where id = 2", b: "update acc set n = n + 1", c: "update acc set n = 50 where id = 1", a: "commit", b: :answer, c: :answer, a: "select * from acc order by id"]},
    {"a routine that waits", [
      a: "begin", a: "update acc set n = 1 where id = 2", b: "do $$ begin insert into sv values (1); begin update acc set n = 2 where id = 2; exception when others then insert into sv values (99); end; insert into sv values (2); end $$", a: "commit", b: :answer, a: "select * from sv order by n", a: "select * from acc order by id"]},
    {"one that wants nothing to change", [
      a: "begin isolation level repeatable read", a: "select sum(n) from acc", a: "select count(*) from acc", a: "commit", b: "update acc set n = 0", a: "select sum(n) from acc"]},
    {"merge and exclude", [
      a: "begin", a: "update acc set n = 1 where id = 1", b: "merge into acc using (values (1, 5), (3, 6)) v(i, m) on id = i when matched then update set n = acc.n + m when not matched then insert values (i, m)", a: "commit", b: :answer, a: "select * from acc order by id",
      a: "create table sv2(r int4range, exclude using gist (r with &&))", a: "begin", a: "insert into sv2 values ('[1,5)')", b: "insert into sv2 values ('[7,9)')", b: "insert into sv2 values ('[4,6)')", a: "commit", b: :answer, a: "select * from sv2 order by r",
      a: "begin", a: "delete from sv2 where r = '[7,9)'", b: "insert into sv2 values ('[8,10)')", a: "commit", b: :answer, a: "select * from sv2 order by r"]},
    {"partitions", [
      a: "create table sv2(id int, n int) partition by range (id)", a: "create table sv2_a partition of sv2 for values from (0) to (10)", a: "create table sv2_b partition of sv2 for values from (10) to (20)", a: "insert into sv2 values (1, 1), (11, 11)",
      a: "begin", a: "update sv2 set n = 2 where id = 1", b: "update sv2 set n = 3 where id = 11", b: "update sv2 set n = 4 where id = 1", a: "commit", b: :answer, a: "begin", a: "update sv2 set id = 12 where id = 1", b: "insert into sv2 values (2, 2)", a: "commit", a: "select * from sv2 order by id"]},
    {"advisory locks", [
      a: "select pg_try_advisory_lock(5)", a: "select pg_try_advisory_lock(5)", b: "select pg_try_advisory_lock(5)", b: "select pg_try_advisory_lock(0, 5)", b: "select pg_advisory_lock(5)", a: "select pg_advisory_unlock(5)", a: "select pg_advisory_unlock(5)", b: :answer,
      a: "select pg_try_advisory_lock(5)", b: "select pg_advisory_unlock_all()", a: "select pg_try_advisory_lock(5)", a: "select pg_advisory_unlock(5)", a: "select pg_advisory_unlock(5)",
      a: "begin", a: "select pg_advisory_xact_lock(9)", b: "select pg_try_advisory_xact_lock(9)", a: "savepoint x", a: "select pg_advisory_xact_lock(10)", a: "rollback to x", b: "select pg_try_advisory_xact_lock(10)", a: "commit", b: "select pg_try_advisory_xact_lock(9)",
      a: "select pg_advisory_lock(1), pg_advisory_lock(2)", b: "select pg_advisory_lock(3), pg_advisory_lock(2)", a: "discard all", b: :answer, b: "select pg_advisory_unlock(3)", b: "select pg_advisory_unlock(3)", b: "select pg_advisory_unlock_all()"]},
    {"a write that waits for a number", [
      a: "select pg_advisory_lock(20)", b: "insert into sv select 200 + g from generate_series(1, 3) g where pg_advisory_lock(20) is not null", a: "select pg_advisory_unlock(20)", b: :answer, a: "select count(*) from sv where n > 200", b: "select pg_advisory_unlock_all()"]},
    {"timeouts", [
      a: "begin", a: "update acc set n = 0 where id = 1", b: "set lock_timeout = '60ms'", b: "update acc set n = 1 where id = 1", b: "begin", b: "select 1", b: "update acc set n = 1 where id = 1", b: "select 1", b: "rollback",
      b: "set lock_timeout = 0", b: "set statement_timeout = '60ms'", b: "update acc set n = 1 where id = 1", b: "select pg_advisory_lock(50)", b: "select 1", b: "set statement_timeout = '400ms'", b: "update acc set n = 1 where id = 1", b: :answer,
      b: "set lock_timeout = '300ms'", b: "update acc set n = 1 where id = 1", b: :answer, b: "set statement_timeout = '10s'", b: "set lock_timeout = '10s'", b: "update acc set n = 7 where id = 1", a: "commit", b: :answer, a: "select n from acc order by id",
      b: "set statement_timeout = '30ms'", b: "select count(*) from generate_series(1, 30000) a, generate_series(1, 30000) b where a + b < 0", b: "select 1",
      b: "do $$ declare n int; begin select count(*) into n from generate_series(1, 30000) a, generate_series(1, 30000) b where a + b < 0; exception when others then raise notice 'caught'; end $$",
      b: "create or replace procedure sv_forever() language plpgsql as $$ begin loop commit; perform 1; end loop; end $$", b: "call sv_forever()", b: "drop procedure sv_forever"]},
    {"deadlock", [a: "begin", a: "update acc set n = 0 where id = 1", b: "begin", b: "select pg_advisory_xact_lock(30)", b: "update acc set n = 0 where id = 1", a: {:either, "select pg_advisory_xact_lock(30)"}, a: "rollback", b: :either, b: "rollback"]},
    {"who leaves lets go", [c: "select pg_advisory_lock(40)", a: "select pg_try_advisory_lock(40)", c: :leave, a: "select pg_try_advisory_lock(40)", a: "select pg_advisory_unlock_all()"]}
  ]

  def run([mine, real, user | only]) do
    ports = for p <- [real, mine], do: String.to_integer(p)
    for p <- ports, do: fresh(p, user)
    cases = for {name, _} = c <- @cases, only == [] or name in only, do: c
    {total, bad} =
      cases |> Enum.with_index() |> Enum.group_by(fn {_, i} -> rem(i, @lanes) end, &elem(&1, 0))
      |> Task.async_stream(fn {lane, cs} -> for c <- cs, do: both(c, ports, user, "together_#{lane}") end, max_concurrency: @lanes, timeout: :infinity)
      |> Enum.flat_map(fn {:ok, rs} -> rs end)
      |> Enum.reduce({0, 0}, fn {name, [x, y]}, {n, bad} ->
        differ = Enum.zip(x, y) |> Enum.reject(fn {{_, p}, {_, q}} -> p == q end)
        for {{step, p}, {_, q}} <- differ, do: IO.puts("#{name}: #{step}\n  postgres #{inspect(p)}\n  microcyte  #{inspect(q)}")
        {n + length(x), bad + length(differ)}
      end)
    IO.puts("#{total} steps, #{bad} differ")
  end

  defp both({name, steps}, ports, user, db), do: {name, ports |> Enum.map(&Task.async(fn -> play(&1, user, db, steps) end)) |> Task.await_many(:infinity)}

  # One database for each lane, so that cases do not get in each other's way.
  defp fresh(port, user) do
    {:ok, z} = Postgrex.SimpleConnection.start_link(__MODULE__.Raw, [], opts(port, user, "postgres"))
    for i <- 0..(@lanes - 1), sql <- ["drop database if exists together_#{i}", "create database together_#{i}"], do: {:ok, _} = Postgrex.SimpleConnection.call(z, sql, 20_000)
    GenServer.stop(z)
  end
  defp opts(port, user, db), do: [hostname: "127.0.0.1", port: port, username: user, database: db, pool_size: 1, max_restarts: 100]

  defp play(port, user, db, steps) do
    opts = opts(port, user, db)
    {:ok, z} = Postgrex.SimpleConnection.start_link(__MODULE__.Raw, [], opts)
    for sql <- ["drop table if exists sv3, sv2, sv, acc cascade", "create table sv(n int)", "create table acc(id int primary key, n int)", "insert into acc values (1, 100), (2, 200)"], do: Postgrex.SimpleConnection.call(z, sql)
    conns = Map.new([:a, :b, :c], fn k -> {:ok, c} = Postgrex.SimpleConnection.start_link(__MODULE__.Raw, [], opts); {k, c} end)
    {out, _} = Enum.map_reduce(steps, %{}, fn {k, step}, waits ->
      case step do
        :leave -> GenServer.stop(conns[k]); Process.sleep(100); {{"#{k} leaves", :ok}, waits}
        :answer -> {{"#{k}: the answer", await(waits[k], 2000)}, Map.delete(waits, k)}
        :either -> _ = await(waits[k], 3000); {{"#{k}: some answer", :ok}, Map.delete(waits, k)}
        {:either, sql} -> _ = await(ask(conns[k], sql), 3000); {{"#{k}: #{sql}", :ok}, waits}
        sql when is_map_key(waits, k) -> {{"#{k}: #{sql} (not sent, still waiting)", :ok}, waits}
        sql -> t = ask(conns[k], sql); r = await(t, 150); {{"#{k}: #{sql}", r}, if(r == :waiting, do: Map.put(waits, k, t), else: waits)}
      end
    end)
    for {_, c} <- conns, Process.alive?(c), do: GenServer.stop(c)
    GenServer.stop(z)
    out
  end

  # A step that hangs is an answer too, and must not end the others.
  defp ask(c, sql), do: Task.async(fn -> try do Postgrex.SimpleConnection.call(c, sql, 8_000) catch :exit, _ -> :hangs end end)
  defp await(nil, _), do: :nothing_to_wait_for
  defp await(t, ms) do
    case Task.yield(t, ms) do
      {:ok, {:ok, [%Postgrex.Result{} = r]}} -> {r.columns, r.rows, r.num_rows}
      {:ok, {:error, e}} -> {:error, e.postgres.code, e.postgres.message}
      {:ok, other} -> other
      nil -> :waiting
    end
  end

  defmodule Raw do
    @behaviour Postgrex.SimpleConnection
    def init(_), do: {:ok, nil}
    def notify(_, _, _), do: :ok
    def handle_call(sql, from, _), do: {:query, sql, from}
    def handle_result(r, from) do
      Postgrex.SimpleConnection.reply(from, case r do %Postgrex.Error{} = e -> {:error, e}; ok -> {:ok, ok} end)
      {:noreply, nil}
    end
  end
end

Together.run(System.argv())
