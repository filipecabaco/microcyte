-- Operators that a database defines itself.
create type cx as (r float8, i float8);
create function cx_add(cx, cx) returns cx language sql immutable strict as $$ select row($1.r + $2.r, $1.i + $2.i)::cx $$;
create function cx_eq(cx, cx) returns bool language sql immutable strict as $$ select $1.r = $2.r and $1.i = $2.i $$;
create function cx_neg(cx) returns cx language sql immutable strict as $$ select row(-$1.r, -$1.i)::cx $$;
create operator + (leftarg = cx, rightarg = cx, function = cx_add, commutator = +);
create operator + (leftarg = cx, rightarg = cx, function = cx_add);
select row(1,2)::cx + row(3,4)::cx; select '(1,2)'::cx + '(3,4)';
create operator - (rightarg = cx, function = cx_neg); select - '(1,2)'::cx;
create operator === (leftarg = cx, rightarg = cx, procedure = cx_eq, commutator = ===, negator = !==, restrict = eqsel, join = eqjoinsel, hashes, merges);
select '(1,2)'::cx === '(1,2)'::cx, row(1,2)::cx === row(1,3)::cx;
create function conc(text, int) returns text language sql immutable as $$ select repeat($1, $2) $$;
create operator ** (leftarg = text, rightarg = int, function = conc); select 'ab'::text ** 3, 'x' ** 2, 'a' ** 1 + 1;
create operator * (leftarg = text, rightarg = int, function = conc); select 'ab'::text * 3; select 2 * 3;
create function fac(int) returns numeric language sql as $$ select case when $1 <= 1 then 1 else $1 * fac2($1 - 1) end $$;
create function dbl(int) returns int language sql immutable as 'select $1 * 2';
create operator @# (rightarg = int, function = dbl); select @# 4, @#4 + 1, 1 + @# 4 * 2; create operator !! (rightarg = int4, function = dbl); select !! 5;
create operator @# (leftarg = int, function = dbl);
create operator ## (function = dbl); create operator ## (leftarg = int, rightarg = int); create operator ## (leftarg = int, rightarg = int, function = nofn); create operator ## (leftarg = int, rightarg = text, function = conc); create operator ## (leftarg = nope, rightarg = int, function = conc); create operator ## (leftarg = text, rightarg = int, function = conc, foo = 1); create operator => (leftarg = text, rightarg = int, function = conc);
create schema os; create operator os.+++ (leftarg = int, rightarg = int, function = int4pl); select 1 +++ 2; select 1 operator(os.+++) 2; set search_path = public, os; select 1 +++ 2, 1 operator(pg_catalog.+) 2; reset search_path;
\do
\do os.*
select oprname, oprkind, oprleft::regtype, oprright::regtype, oprresult::regtype, oprcode, oprcanhash, oprcanmerge, oprcom, oprnegate from pg_operator where oprnamespace = 'public'::regnamespace order by 1, 3;
create table w (id int, c cx, s text); insert into w values (1, '(1,2)', 'a'), (2, '(3,4)', 'b');
select * from w where c === '(1,2)'; select id, s ** id from w order by s ** id desc; select 'a' ** null;
create view wv as select id, s ** 2 as d, @# id as e, c === '(1,2)'::cx as f from w where c === '(1,2)'::cx; select * from wv; \d+ wv
create index on w ((s ** 2)); alter table w add check (s ** 1 <> 'zz'); \d w
drop operator ** (text, int); drop function conc(text, int); drop operator nope (int, int); drop operator if exists @@@@ (int, int); drop operator @@@@ (int, int); drop operator @# (none, int); drop operator !! (none, int4);
drop operator ** (text, int) cascade; \d w
comment on operator + (cx, cx) is 'adds'; comment on operator !! (none, int) is 'x';
alter operator + (cx, cx) owner to me; alter operator + (cx, cx) set schema os; alter operator + (cx, cx) set (restrict = none); alter operator === (cx, cx) set (restrict = none, join = eqjoinsel);
select '(1,2)'::cx + '(1,2)'::cx; select 1 ~~~ 2; select 1 ## 'a';
drop function cx_eq(cx, cx); drop function cx_eq(cx, cx) cascade; drop type cx cascade;
create aggregate asum(text) (sfunc = textcat, stype = text); select 'a'::text || 'b';
select ~4 + 1, @ -5, |/ 25.0::float8, @(-2) + 1; select 2 * -3, - 2 ^ 2;
create operator public.<+> (leftarg = int, rightarg = int, function = int4pl, commutator = operator(public.<+>)); select 1 <+> 2, 1 operator(public.<+>) 2, 3 operator(pg_catalog.*) 4; select 1 operator(nope.<+>) 2; select 1 operator(os.<+>) 2;
create operator <+> (leftarg = numeric, rightarg = numeric, function = numeric_mul); select 1.5 <+> 2, 2::smallint <+> 3::smallint, 2 <+> '3', '2' <+> '3';
create function eqi(int, int) returns bool language sql immutable as 'select $1 = $2'; create operator =~= (leftarg = int, rightarg = int, function = eqi, commutator = =~=, hashes);
create operator =~= (leftarg = int4, rightarg = int8, function = eqi); create operator <=> (leftarg = int, rightarg = int, function = int4eq, negator = <=>); create operator <=> (leftarg = int, rightarg = int, function = dbl); create operator <=> (leftarg = int, rightarg = int, function = int4pl, hashes); create operator %% (rightarg = int, function = dbl, commutator = %%);
create table o (id int, n int default 2 <+> 3, m int generated always as (@# 4) stored, check (id <+> 1 > 0)); insert into o (id) values (1), (-1); insert into o (id) values (1); select * from o; select a.id from o a join o b on a.id =~= b.id where a.id = any(array[1]) and a.id =~= 1;
drop operator <+> (int, int); drop operator <+> (int, int), <+> (numeric, numeric) cascade; insert into o (id) values (5); select * from o;
drop operator + (int, int); drop operator - (none, int); drop operator + (int); drop operator + (int, none); alter operator @# (none, int) set (leftarg = int); alter operator @# (none, int) set (foo = 1); alter operator @# (none, int) set schema os; drop schema os; drop schema os cascade; select @# 4;
begin; create operator @@@ (leftarg = int, rightarg = int, function = int4mi); select 5 @@@ 3; rollback; select 5 @@@ 3;
create role opr; set role opr; drop operator =~= (int, int); alter operator =~= (int, int) owner to opr; reset role; alter operator =~= (int, int) owner to opr; drop role opr; drop owned by opr; drop role opr; select 1 =~= 1;
