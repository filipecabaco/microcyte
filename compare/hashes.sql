-- The hashes of values.
select hashtext('abc'), hashtext(''), hashtextextended('abc', 0), hashtextextended('abc', 1), hashtextextended('abcdefghijklmnopqrstuvwxyz', -5), hashint4(1), hashint4extended(1,0), hashint8(1), hashint8(-1), hashint8(5000000000), hashint8extended(-1, 7), hashint2(3::int2), hashoid(5), hashname('abc');
select hash_array(array[1,2]), hash_array_extended(array[1,2], 0), hash_array_extended(array[1,null], 5), hash_array_extended('{}'::int[], 9), hash_array(array['a','b']);
select hashfloat8(1.5), hashfloat8(0), hashfloat8extended(0, 5), hashfloat4(1.5::float4), hashbpchar('ab  '::char(4)), uuid_hash('a0eebc99-9c0b-4ef8-bb6d-6bb9bd380a11'), timestamp_hash('2024-01-01'), timestamp_hash('infinity'), time_hash('10:00'), hashbool(true), hashdate('1999-01-01'), hashdate('-infinity'), hashbytea('\x0102');
create type hf as (c text, v int);
select hash_array_extended(array[('a',1),('b',null)]::hf[], 0), hash_array_extended(array[('a',1),('b',null)]::hf[], 1), hash_record(('a',1)::hf), hash_record_extended(('a',null)::hf, 3);
