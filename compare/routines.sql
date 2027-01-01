create table acc(id int primary key, bal numeric(10,2) not null default 0, kind text);
create table hist(id bigint generated always as identity, op text, was jsonb, now jsonb, who text default current_user);
create function hist_tf() returns trigger as $$
begin
  if (tg_op = 'INSERT') then insert into hist(op, now) values ('I', to_jsonb(new));
  elsif (tg_op = 'UPDATE') then insert into hist(op, was, now) select 'U', to_jsonb(old), to_jsonb(new);
  else insert into hist(op, was) values ('D', row_to_json(old)::jsonb); end if;
  return null;
end;
$$ language plpgsql security definer;
create trigger h after insert or update or delete on acc for each row execute procedure hist_tf();
insert into acc values (1, 10, 'a'), (2, 20.5, null);
update acc set bal = bal + 1;
delete from acc where id = 2;
select op, was, now from hist order by id;
create function touch() returns trigger as $$ begin if new is distinct from old then new.kind := coalesce(new.kind, '') || '!'; end if; return new; end $$ language plpgsql;
create trigger touch before update on acc for each row execute function touch();
update acc set bal = bal;
update acc set bal = 0 returning *;
create function transfer(a int, b int, amt numeric) returns void as $$
declare got acc;
begin
  select * into got from acc where id = a for update;
  if got.bal < amt then raise exception 'insufficient funds: % < %', got.bal, amt using hint = 'top up'; end if;
  update acc set bal = bal - amt where id = a;
  update acc set bal = bal + amt where id = b;
end $$ language plpgsql;
insert into acc values (3, 100);
select transfer(3, 1, 30);
select transfer(1, 3, 300);
select id, bal from acc order by id;
\df

\sf transfer
\d acc
select pg_get_functiondef('transfer'::regproc);
select pg_get_triggerdef(oid) from pg_trigger where not tgisinternal order by tgname;
select tgname, tgenabled, tgtype, tgrelid::regclass, tgfoid::regproc from pg_trigger where not tgisinternal order by 1;
select proname, prokind, provolatile, proisstrict, prosecdef, proretset, pronargs, pronargdefaults, prorettype::regtype, proargtypes, proargnames, proargmodes, prosrc from pg_proc where pronamespace = 'public'::regnamespace order by 1;
select lanname, lanpltrusted from pg_language order by oid;
select pg_get_function_arguments('transfer'::regproc), pg_get_function_result('transfer'::regproc), pg_get_function_identity_arguments('transfer'::regproc);
select routine_name, routine_type, data_type from information_schema.routines where routine_schema = 'public' order by 1;
select trigger_name, event_manipulation, action_timing, action_orientation, action_statement from information_schema.triggers order by 1, 2;
select relname, relhastriggers from pg_class where relname in ('acc', 'hist') order by 1;
create view va as select id, bal from acc;
create function va_ins() returns trigger language plpgsql as $$ begin insert into acc(id, bal) values (new.id, new.bal * 100); return new; end $$;
create trigger vi instead of insert on va for each row execute function va_ins();
insert into va values (50, 1) returning *;
select * from acc where id = 50;
create function va_upd() returns trigger language plpgsql as $$ begin if tg_op = 'DELETE' then delete from acc where id = old.id; return old; end if; update acc set bal = new.bal + 5 where id = old.id; return new; end $$;
create trigger vu instead of update or delete on va for each row execute function va_upd();
update va set bal = 7 where id = 50 returning *;
delete from va where id = 50 returning id;
select * from acc order by id;
create function imm(int) returns int language sql immutable as 'select $1 * 2';
create index on acc (imm(id));
create function vol(int) returns int language sql as 'select $1 * 2';
create index on acc (vol(id));
create table gen(a int, b int generated always as (imm(a)) stored, c int default imm(4), check (imm(a) < 100));
insert into gen(a) values (3) returning *;
insert into gen(a) values (60);
\d gen
drop function imm(int);
create view vf as select imm(id) x from acc;
drop function imm(int) cascade;
\d gen
do $$ declare c cursor for select id from acc order by id; v int; begin open c; loop fetch c into v; exit when not found; raise notice 'got %', v; end loop; close c; end $$;
do $$ declare r record; begin for r in execute 'select 1 a, 2 b' loop raise notice '%', r; end loop; end $$;
do $$ <<outerb>> declare x int := 1; begin declare x int := 2; begin raise notice '% %', x, outerb.x; end; end $$;
create function rt() returns record language sql as 'select 1, ''a''::text';
select * from rt() as t(a int, b text);
select * from rt();
create function agg(a int[]) returns int language plpgsql as $$ declare s int = 0; begin for i in 1 .. array_length(a, 1) loop s = s + a[i]; end loop; return s; end $$;
select agg(array[1,2,3]);
alter function agg(int[]) immutable strict parallel safe;
alter function agg(int[]) set search_path = public;
\sf agg
alter function agg(int[]) rename to agg2;
alter function agg2(int[]) owner to me;
comment on function agg2(int[]) is 'sums';
select obj_description('agg2'::regproc, 'pg_proc');
create schema s2; alter function agg2(int[]) set schema s2;
select s2.agg2('{4,5}');
select agg2('{4,5}');
drop schema s2;
drop schema s2 cascade;
begin; select transfer(3, 1, 1); rollback;
select bal from acc where id = 3;
create or replace function rec_tr() returns trigger language plpgsql as $$ begin if pg_trigger_depth() < 3 then insert into acc(id) values (new.id + 1000); end if; return new; end $$;
create trigger rec after insert on acc for each row execute function rec_tr();
insert into acc(id) values (7);
select id from acc order by id;
