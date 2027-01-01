create table d(id int primary key, name text);
insert into d values (1, 'eng'), (2, null);
select row_to_json(d), to_jsonb(d), to_json(d) from d order by id;
select json_agg(d), jsonb_agg(d) from d;
select json_agg(t) from (select id, name from d order by id) t;
select json_build_object('b', 1, 'a', array[1,2], 'c', 'x'), json_build_array(1, 'a', null), json_object_agg(id, name) from d;
select to_json(array[1,2]), to_json('x'::text), json_agg(array[1,2]), to_jsonb(array[1,2]);
select generate_series(1, 3), 'x';
select id, unnest(array[1, 2]) from d order by 1, 2;
select generate_series(1, 2), generate_series(1, 3);
insert into d select generate_series(10, 12), 'gen';
select count(*) from d;
select format('%s-%I-%L-%%', 1, 'A b', null), format('x'), trunc(2.567, 1), trunc(-2.5);
select to_char('2024-05-06 13:04:05.678'::timestamp, 'YYYY-MM-DD HH12:MI:SS.MS AM Day Mon Month"T"Q DDD D');
select '{"a":1,"b":2}'::jsonb - 'a', '["a","b"]'::jsonb - 'a', '[1,2,3]'::jsonb - 1, '[1,2,3]'::jsonb - -1, '{"a":1,"b":2,"c":3}'::jsonb - array['a','c'];
select 5 & 3, 5 | 3, 5 # 3, 1 << 3, 16 >> 2, 1 << 33, 1::bigint << 33, -8 >> 1, ~5, 1::smallint << 15;
create table p(id int primary key);
create table k(p int references p on delete cascade);
insert into p values (1); insert into k values (1);
update p set id = 2;
select * from k;
delete from p;
select * from k;
create table x(a, b) as select 1, 'z'::text;
select * from x;
create table y as select id, upper(name) as n from d where id < 11 order by id;
\d y
update x set (a, b) = (5, 'q');
select * from x;
update x set (a, b) = (5);
start transaction;
commit;
reset application_name;
select 'epoch'::date, 'epoch'::timestamptz;
select case when true then id end, (select 1), exists(select 1), '1'::int::text, (id + 1)::text from d where id = 1;
create table seqs(id serial, b bigserial);
\d seqs_id_seq
\d seqs_b_seq
