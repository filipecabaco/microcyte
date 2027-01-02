-- What pg_type says about types that somebody made. Drivers choose by it how to read and send them.
create type mood as enum ('a', 'b'); create type pair as (a int, b text); create type span as range (subtype = int4); create table tab(i int);
create domain d_int as int; create domain d_text as text; create domain d_mood as mood; create domain d_ints as int[]; create domain d_pair as pair; create domain d_span as int4range;
create domain d_many as int4multirange; create domain d_money as money; create domain d_uuid as uuid; create domain d_time as timestamptz(3); create domain d_inet as inet; create domain d_over as d_mood;
select typname, typinput, typoutput, typreceive, typsend, typlen, typbyval, typtype, typcategory from pg_type where typname ~ '^(mood|pair|span.*|tab|d_.*)$' order by 1;
select typinput::regproc::oid, typoutput::regproc::oid, typreceive::regproc::oid, typsend::regproc::oid from pg_type where typname in ('mood', 'd_mood') order by typname;
