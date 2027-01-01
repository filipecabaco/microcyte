-- EXCLUDE constraints.
create table book (room text, during tsrange, who text, exclude using gist (during with &&));
insert into book values ('a', '[2026-01-01,2026-01-05)', 'x');
insert into book values ('b', '[2026-01-05,2026-01-07)', 'y');
insert into book values ('a', '[2026-01-04,2026-01-06)', 'z');
insert into book values ('a', null, 'n'), ('a', null, 'm');
insert into book values ('q', '[2026-01-02,2026-01-03)', 'k') on conflict do nothing;
insert into book values ('q', '[2026-01-02,2026-01-03)', 'k') on conflict on constraint book_during_excl do nothing;
insert into book values ('q', '[2026-01-02,2026-01-03)', 'k') on conflict on constraint book_during_excl do update set who = 'u';
insert into book values ('q', '[2026-01-02,2026-01-03)', 'k') on conflict (during) do nothing;
update book set during = '[2026-01-01,2026-01-04)' where who = 'x';
update book set during = '[2026-01-01,2026-01-06)' where who = 'x';
update book set who = 'xx' where who = 'x';
select * from book order by who;
delete from book where who = 'y';
insert into book values ('a', '[2026-01-04,2026-01-06)', 'z');
select conname, contype, condeferrable, pg_get_constraintdef(oid) from pg_constraint where conrelid = 'book'::regclass;
select indexrelid::regclass, indisunique, indisexclusion, indisprimary, pg_get_indexdef(indexrelid) from pg_index where indrelid = 'book'::regclass;
\d book
-- names, conditions and expressions
create table e1 (a int4range, b int, c text, constraint apart exclude using gist (a with &&) where (b > 0));
insert into e1 values ('[1,5)', 1, 'a'), ('[2,6)', 0, 'b'), ('[3,4)', -1, 'c');
insert into e1 values ('[4,9)', 1, 'd');
update e1 set b = 5 where c = 'b';
\d e1
create table e2 (lo int, hi int, exclude using gist (int4range(lo, hi) with &&));
insert into e2 values (1, 5), (5, 9);
insert into e2 values (4, 6);
\d e2
create table e3 (a int, exclude using btree (a with =));
insert into e3 values (1), (2), (null), (null);
insert into e3 values (1);
\d e3
create table e4 (a int, b text, exclude using hash (b with =));
insert into e4 values (1, 'x');
insert into e4 values (2, 'x');
create table e5 (a int, b int, exclude (a with =));
create table e6 (a int4range, exclude using gist (a with <<));
create table e7 (a int4range, exclude using btree (a with &&));
create table e8 (a int, exclude using gist (a with =));
create table e9 (a int4range, exclude using gist (nope with &&));
create table e10 (a int4range, exclude using gist (a));
-- added later
create table l1 (a int4range, b int);
insert into l1 values ('[1,5)', 1), ('[4,8)', 2);
alter table l1 add constraint l1_x exclude using gist (a with &&);
delete from l1 where b = 2;
alter table l1 add constraint l1_x exclude using gist (a with &&);
alter table l1 add constraint l1_x exclude using gist (a with &&);
alter table l1 add exclude using gist (a with &&) include (b);
insert into l1 values ('[2,3)', 9);
\d l1
alter table l1 rename constraint l1_x to l1_y;
insert into l1 values ('[2,3)', 9);
alter table l1 drop constraint l1_y;
alter table l1 drop constraint l1_a_b_excl;
insert into l1 values ('[2,3)', 9);
\d l1
-- checked at the end
create table d1 (a int4range, n int, exclude using gist (a with &&) deferrable initially deferred);
begin;
insert into d1 values ('[1,5)', 1), ('[4,8)', 2);
delete from d1 where n = 1;
commit;
begin;
insert into d1 values ('[1,5)', 1);
commit;
select * from d1 order by n;
insert into d1 values ('[1,2)', 1);
insert into d1 values ('[1,2)', 1);
create table d2 (a int4range, n int, constraint d2_x exclude using gist (a with &&) deferrable);
insert into d2 values ('[1,5)', 1), ('[5,8)', 2);
update d2 set a = case n when 1 then int4range(5, 8) else int4range(1, 5) end;
begin;
set constraints d2_x deferred;
insert into d2 values ('[1,3)', 3);
set constraints d2_x immediate;
rollback;
\d d1
-- copies
create table c1 (like book including all);
\d c1
drop index book_during_excl;
create table c2 (a int4range, b int4range, exclude using gist (a with &&, b with &&), exclude using gist (a with =));
insert into c2 values ('[1,5)', '[1,5)'), ('[1,4)', '[5,9)'), ('[7,9)', '[1,9)');
insert into c2 values ('[1,2)', '[4,6)');
insert into c2 values ('[1,5)', '[20,22)');
select conname, pg_get_constraintdef(oid) from pg_constraint where conrelid = 'c2'::regclass order by 1;
alter table c2 drop column b;
\d c2
