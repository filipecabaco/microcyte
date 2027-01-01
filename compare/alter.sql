create table p(id serial primary key, a varchar(20) default '7', b int not null default 3, c text unique, n numeric(6,2), u text, constraint pos check (b > 0));
insert into p(a,b,c,n,u) values ('12',5,'x',1.55,'A'),('13',6,'X',2.45,'a');
create table q(id serial primary key, p_id int references p(id) on delete cascade);
insert into q(p_id) values (1);
alter table p alter column b type bigint, alter column b set not null, alter column b drop default;
alter table p alter column a type int;
alter table p alter column a type int using a::int;
alter table p alter column a drop default;
alter table p alter column a type int using a::int;
alter table p alter column a type text, alter column a set default 'zz';
alter table p alter n type int;
alter table p alter n type varchar(1);
alter table p alter n type varchar(3) using (n + 100)::text;
create extension if not exists citext;
alter table p alter c type citext;
alter table p alter b type timestamp;
alter table p alter b type boolean using b > 5;
alter table p alter b type text;
alter table p alter id type text;
alter table p alter id type bigint;
alter table q alter p_id set data type bigint;
alter table p alter nope type int;
alter table p alter u type varchar(5), add x int;
select * from p order by id;
insert into p(b,c) values (1,'n') returning a, id;
\d p
\d q
delete from p where id = 1; select count(*) from q;
create index old_i on p(u);
alter index old_i rename to new_i;
alter index old_i rename to x;
alter index if exists old_i rename to x;
comment on table p is 'the p''s'; comment on column p.u is 'you'; comment on index new_i is 'idx'; comment on column p.zz is 'q';
begin; comment on table p is 'other'; rollback;
select obj_description('p'::regclass), obj_description('p'::regclass,'pg_class'), col_description('p'::regclass, 6), obj_description('new_i'::regclass,'pg_class');
alter table p rename column u to uu;
comment on table p is null;
\d+ p
\dt+ q
select array['a',1,null]::text[], array[1,'2']::int[], array['1','2']::int[], array[1.6, 2]::int[], array[]::text[];
select '{"tags":[{"name":"red"}]}'::jsonb #> array['tags',0,'name']::text[];
select array_remove(array[1,2,3,2], 2), array_remove(array[1,null], null), array_remove(null::int[], 1);
select distinct on (lower(t)) t from (values ('b'),('A'),('a'),('B')) v(t) order by lower(t), t desc;
select distinct on (length(t)) t from (values ('bb'),('A'),('a'),('Bb')) v(t) order by length(t) desc, t;
select distinct on (lower(t)) t from (values ('b'),('A')) v(t) order by t;
select '\x0102'::bytea like '\x0102', 'abc'::bytea like 'a%';
drop table q, p;
