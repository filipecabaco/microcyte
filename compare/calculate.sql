-- Functions that only calculate: numbers, text, bytes, times, JSON and addresses.
-- Angles are rounded, since the last digits are up to the machine.
select x, round(sin(x)::numeric, 12), round(cos(x)::numeric, 12), round(tan(x)::numeric, 12), round(cot(x + 0.4)::numeric, 12), round(atan(x)::numeric, 12) from unnest(array[-3, -0.5, 0, 0.7, 2, 100]::float8[]) x;
select x, round(asin(x)::numeric, 12), round(acos(x)::numeric, 12), round(atanh(x)::numeric, 12), round(asinh(x)::numeric, 12), round(erf(x)::numeric, 12), round(erfc(x)::numeric, 12) from unnest(array[-0.9, 0, 0.25, 0.5]::float8[]) x;
select x, sind(x), cosd(x), tand(x), cotd(x) from unnest(array[0, 30, 45, 60, 90, 120, 135, 150, 180, 270, 300, 360, -30, -90, 720]::float8[]) x;
select asind(0.5), acosd(0.5), atand(1), asind(1), acosd(-1), atan2(1, 1), atan2d(1, 1), atan2d(-1, 0), round(sinh(1)::numeric, 12), round(cosh(1)::numeric, 12), round(tanh(1)::numeric, 12), round(acosh(2)::numeric, 12);
select asin(2); select acos(-1.1); select acosh(0.5); select atanh(2); select sin('inf'); select sind('-inf'); select atanh(1), atanh(-1), sin('nan');
select cbrt(27), cbrt(-8), degrees(pi()), radians(180), pi(), gamma(5), round(gamma(0.5)::numeric, 10), round(gamma(-1.5)::numeric, 10), round(lgamma(10)::numeric, 10), round(lgamma(0.3)::numeric, 10);
select gamma(0); select gamma(200); select gamma(-1);
select div(9, 4), div(-9, 4), div(9.5, 0.3), div(1e20, 7); select div(1, 0);
select gcd(1071, 462), gcd(-12, 18), gcd(0, 5), gcd(0, 0), gcd(12::bigint, 20), gcd(1.5, 0.45), lcm(4, 6), lcm(-4, 6), lcm(0, 3), lcm(1.5, 0.45), lcm(10::bigint, 15);
select lcm(2147483647, 2); select gcd((-2147483648)::int, 0);
select factorial(0), factorial(5), factorial(20), factorial(25); select factorial(-1);
select scale(8.4100), min_scale(8.4100), trim_scale(8.4100), trim_scale(100), min_scale(0.000), trim_scale(-1.10), scale(null);
select width_bucket(5.35, 0.024, 10.06, 5), width_bucket(-1, 0, 10, 5), width_bucket(10, 0, 10, 5), width_bucket(3, 10, 0, 5), width_bucket(5.35::float8, 0.024, 10.06, 5), width_bucket(0::float8, 0, 1, 3), width_bucket(1::float8, 0, 1, 3);
select width_bucket(1, 0, 10, 0); select width_bucket(1, 3, 3, 4); select width_bucket('nan'::float8, 0, 1, 3);
select bool_and(r between 3 and 7), count(distinct r) from (select random(3, 7) r from generate_series(1, 300)) x;
select bool_and(r between -1.5 and 2.25), max(scale(r)) from (select random(-1.5, 2.25) r from generate_series(1, 300)) x;
select bool_and(r between -9223372036854775808 and 9223372036854775807) from (select random(-9223372036854775808, 9223372036854775807) r from generate_series(1, 30)) x;
select random(5, 1); select random(4, 4), random_normal(7, 0), random_normal() < 100;
select to_hex(255), to_hex(-1), to_hex(-1::bigint), to_hex(0), to_bin(10), to_bin(-2), to_oct(64), to_oct(-8::bigint);
select bit_count(b'10110'), bit_count('\x1234'::bytea), bit_length('jose'), bit_length('\x1234'::bytea), bit_length(b'101'), length(b'10101'), octet_length(b'101010101');
-- Text.
select translate('12345', '143', 'ax'), translate('añb', 'ñ', 'n'), translate('abc', '', 'x'), translate('aab', 'aa', 'xy');
select overlay('Txxxxas' placing 'hom' from 2 for 4), overlay('abcdef' placing 'XX' from 3), overlay('abc', 'zz', 2), overlay('abc' placing 'zz' from 2 for 0), overlay('abc' placing 'zz' from 10), overlay('\x1234567890'::bytea placing '\x0203' from 2 for 3);
select overlay('abc' placing 'z' from 0); select overlay('abc' placing 'zz' from 3 for -2);
select unistr('d\0061t\+000061'), unistr('d\u0061t\U00000061'), unistr('a\\b'), unistr('\D83D\DE00'); select unistr('\D83D'); select unistr('wrong: \db99\0061'); select unistr('\x');
select casefold('ABC'), character_length('abc'), quote_literal(42), quote_literal(E'a\\b'), quote_literal('O''Reilly'), quote_nullable(null), quote_nullable(1.5), quote_literal(true), quote_literal(null::int);
select parse_ident('"SomeSchema".someTable'), parse_ident('a.b.c'), parse_ident(' Foo . "Bar""x" '), parse_ident('foo(x)', false);
select parse_ident('foo(x)'); select parse_ident('foo.'); select parse_ident('.foo'); select parse_ident('"foo'); select parse_ident('""'); select parse_ident('1a'); select parse_ident('');
-- Bytes.
select substr('\x1234567890'::bytea, 3, 2), substring('\x1234567890'::bytea from 3), substring('\x1234567890'::bytea from -1 for 4), position('\x5678'::bytea in '\x1234567890'::bytea), position('\x99'::bytea in '\x12'::bytea), btrim('\x1234567890'::bytea, '\x9012'::bytea), ltrim('\x1234'::bytea, '\x12'::bytea), rtrim('\x1234'::bytea, '\x34'::bytea), reverse('\xabcd'::bytea);
select substr('\x12'::bytea, 1, -1);
select md5('\x616263'::bytea), sha224('abc'::bytea), sha384('abc'::bytea), sha512('abc'::bytea), crc32('abc'::bytea), crc32c('abc'::bytea);
select get_byte('\x1234567890'::bytea, 4), set_byte('\x1234567890'::bytea, 4, 64), get_bit('\x1234567890'::bytea, 30), set_bit('\x1234567890'::bytea, 30, 0), get_bit(b'101010', 3), set_bit(b'101010', 0, 0);
select get_byte('\x12'::bytea, 1); select get_bit('\x12'::bytea, 8); select get_bit(b'101', 5); select set_bit('\x12'::bytea, 1, 2);
select convert_from('\x616263'::bytea, 'UTF8'), convert_from('\xe9'::bytea, 'LATIN1'), convert_to('é', 'UTF8'), convert_to('é', 'latin1'), convert('\xe9'::bytea, 'LATIN1', 'UTF8');
-- Regular expressions.
select regexp_match('foobarbequebaz', 'bar.*que'), regexp_match('foobarbequebaz', '(bar)(beque)'), regexp_match('abc', 'x'), regexp_match('abc', '(x)?b'), regexp_match('ABC', 'b', 'i'), regexp_match('foobarbequebaz', 'ba|bar'), regexp_match('aXbb', '(a.*?b)');
select regexp_match('abc', 'b', 'g'); select regexp_match('abc', 'b', 'z'); select regexp_match('a', '(');
select regexp_count('123456789012', '\d\d\d', 2), regexp_count('abc', ''), regexp_count('ABCABCABCABC', 'abc', 1, 'i'), regexp_count('abc', 'b', 9); select regexp_count('a', 'a', 0);
select regexp_instr('number of your street, town zip, FR', '[^,]+', 1, 2), regexp_instr('ABCDEFGHI', '(c..)(...)', 1, 1, 0, 'i', 2), regexp_instr('abcabc', 'b', 1, 2, 1), regexp_instr('abc', 'x'); select regexp_instr('a', 'a', 1, 0); select regexp_instr('a', 'a', 1, 1, 2);
select regexp_like('Hello World', 'world$', 'i'), regexp_like(E'a\nb', 'a.b'), regexp_like(E'a\nb', 'a.b', 'n'), regexp_like(E'a\nb', '^b'), regexp_like(E'a\nb', '^b', 'n'), regexp_like('a b', 'a b', 'x'), regexp_like('a.b', 'a.b', 'q'), E'a\nb' ~ 'a.b';
select regexp_split_to_array('hello world', '\s+'), regexp_split_to_array('the quick', '\s*'), regexp_split_to_array('a,b,,c', ','), regexp_split_to_array(',a', ','), regexp_split_to_array('', ','), regexp_split_to_array('aXbxc', 'x', 'i');
select regexp_substr('number of your street, town zip, FR', '[^,]+', 1, 2), regexp_substr('ABCDEFGHI', '(c..)(...)', 1, 1, 'i', 2), regexp_substr('abc', 'x'), substring('foobar' from 'o(.)b'), substring('foobar', 'o.b'), substring('foobar' from '(x)?b');
select regexp_replace('foobarbaz', 'b..', 'X'), regexp_replace('foobarbaz', 'b..', 'X', 'g'), regexp_replace('foobarbaz', 'b(..)', 'X\1Y', 'g'), regexp_replace('abc', 'b', '[\&]'), regexp_replace('abc', 'b', '\\'), regexp_replace('abcabc', 'b', 'X', 1, 2), regexp_replace('abcabc', 'b', 'X', 3), regexp_replace('abcabc', 'b', 'X', 1, 0), regexp_replace('ABC', 'b', 'x', 1, 1, 'i'), regexp_replace('abc', '', '-', 'g'), regexp_replace('abc', 'x*', '-', 'g');
-- Times.
set timezone = 'UTC';
select age(timestamp '2001-04-10', timestamp '1957-06-13'), age(timestamp '1957-06-13', timestamp '2001-04-10'), age(timestamp '2024-03-31', timestamp '2024-02-29'), age(timestamp '2024-01-01 10:00', timestamp '2023-12-31 23:30'), age(timestamptz '2024-05-01', timestamptz '2024-05-01');
select age(date '2024-03-01', d) from generate_series(0, 70) n, lateral (select (date '2023-12-25' + n) d) x;
select age(d, date '2023-02-28') from generate_series(0, 400, 7) n, lateral (select (date '2022-12-25' + n) d) x;
select make_date(2013, 7, 15), make_time(8, 15, 23.5), make_timestamp(2013, 7, 15, 8, 15, 23.5), make_timestamptz(2013, 7, 15, 8, 15, 23.5), make_timestamptz(2013, 7, 15, 8, 15, 23.5, 'UTC'), make_time(24, 0, 0), make_time(1, 2, 60);
select make_date(2013, 2, 30); select make_date(2013, 13, 1); select make_time(25, 0, 0); select make_time(1, 60, 5.5); select make_timestamp(2013, 1, 1, 24, 1, 0);
select make_interval(days => 10), make_interval(1, 2, 3, 4, 5, 6, 7.5), make_interval(), make_interval(years => 1, secs => 0.25), make_interval(2, mins => 90), make_interval(weeks => -1);
select justify_hours(i), justify_days(i), justify_interval(i) from unnest(array['27 hours', '35 days', '1 mon -1 hour', '-1 mon 1 hour', '40 days -30 hours', '-40 days 30 hours', '1 day -1 hour', '1 year 65 days 49 hours', '-1 mon 31 days', '2 mons -1 day -25:00']::interval[]) i;
select date_bin('15 minutes', timestamp '2020-02-11 15:44:17', timestamp '2001-01-01'), date_bin('15 minutes', timestamptz '2020-02-11 15:44:17+00', timestamptz '2001-01-01 00:02:30+00'), date_bin('7 days', timestamp '2000-01-01', timestamp '2020-01-01');
select date_bin('1 month', timestamp '2020-02-11', timestamp '2001-01-01'); select date_bin('0 days', timestamp '2020-02-11', timestamp '2001-01-01');
select date_add(timestamptz '2024-01-31 00:00+00', '1 month'), date_subtract(timestamptz '2024-03-31 00:00+00', '1 month'), date_add(timestamptz '2024-01-31 00:00+00', '1 day', 'UTC');
select isfinite(date '2001-02-16'), isfinite(timestamp '2001-02-16 21:28:30'), isfinite(interval '21 days');
select u, date_trunc(u, interval '1234 years 7 months 20 days 15:42:17.123456'), date_trunc(u, interval '-5 years -7 months -20 days -15:42:17.123456') from unnest(array['millennium', 'century', 'decade', 'year', 'quarter', 'month', 'day', 'hour', 'minute', 'second', 'milliseconds', 'microseconds']) u;
select date_trunc('week', interval '1 day'); select date_trunc('foo', interval '1 day');
select (date '2001-02-16', date '2001-12-21') overlaps (date '2001-10-30', date '2002-10-30'), (date '2001-02-16', interval '100 days') overlaps (date '2001-10-30', date '2002-10-30'), (date '2001-10-29', interval '1 day') overlaps (date '2001-10-30', interval '1 day'), (date '2001-10-30', date '2001-10-30') overlaps (date '2001-10-30', date '2001-10-31'), (time '10:00', time '12:00') overlaps (time '11:00', time '13:00');
select (date '2001-01-01', null::date) overlaps (date '2001-01-02', date '2001-01-03'), (date '2001-01-02', null::date) overlaps (date '2001-01-01', date '2001-01-03'), (null::date, null::date) overlaps (date '2001-01-01', date '2001-01-03'), (date '2001-01-05', null::date) overlaps (date '2001-01-01', date '2001-01-03');
select uuid_extract_version('41db1265-8bc1-4ab3-992f-885799a4af1d'), uuid_extract_version('019535d9-3df7-79fb-b466-fa907fa17f9e'), uuid_extract_timestamp('019535d9-3df7-79fb-b466-fa907fa17f9e'), uuid_extract_timestamp('c232ab00-9414-11ec-b3c8-9f6bdeced846'), uuid_extract_version('00000000-0000-0000-0000-000000000000'), uuid_extract_version(uuidv4()), uuid_extract_version(uuidv7());
-- JSON.
select array_to_json('{{1,5},{99,100}}'::int[]), array_to_json(array['a', null]), array_to_json(array[1, 2], true), json_object('{a, 1, b, "def", c, 3.5}'), json_object('{{a, 1}, {b, "def"}}'), json_object('{a,b}', '{1,2}'), jsonb_object('{b, 1, a, null}'), jsonb_object('{a,b}', '{1,2}');
select json_object('{a}'); select json_object('{{a,b,c}}'); select json_object('{a,b}', '{1}'); select json_object('{null,b}'); select json_object('{}');
select jsonb_pretty('[{"f1":1, "f2":null}, 2, {}, [], "x\"y", {"a":{"b":[1,true]}}]'); select jsonb_pretty('1'), jsonb_pretty('{}');
select jsonb_strip_nulls('[{"f1":1, "f2":null}, 2, null, 3, {"a":{"b":null}}]'), jsonb_strip_nulls('[1, null, {"a": [null, 2]}]', true);
select jsonb_insert('{"a": [0,1,2]}', '{a, 1}', '"new"'), jsonb_insert('{"a": [0,1,2]}', '{a, 1}', '"new"', true), jsonb_insert('{"a": 1}', '{b}', '2'), jsonb_insert('[0,1]', '{-1}', '9', true), jsonb_insert('[0,1]', '{5}', '9'), jsonb_insert('[0,1]', '{-9}', '9'), jsonb_insert('{"a":{"b":1}}', '{a,c}', '2'), jsonb_insert('{"a":1}', '{x,y}', '2');
select jsonb_insert('{"a": 1}', '{a}', '2'); select jsonb_insert('[1]', '{a}', '2'); select jsonb_insert('1', '{a}', '2');
select jsonb_set_lax('{"f1":1,"f2":2}', '{f1}', null), jsonb_set_lax('{"f1":1}', '{f1}', null, true, 'return_target'), jsonb_set_lax('{"f1":1}', '{f1}', '5', true, 'raise_exception'); select jsonb_set_lax('{"f1":1}', '{f1}', null, true, 'raise_exception'); select jsonb_set_lax('{"f1":1}', '{f1}', null, true, 'x');
-- Addresses.
select a, abbrev(a), host(a), hostmask(a), netmask(a), network(a), broadcast(a), masklen(a), family(a) from unnest(array['10.1.0.0/16', '192.168.1.5/24', '192.168.1.5', '10.1.2.3/0', '2001:4f8:3:ba::/64', '::1', '172.16.9.9/13']::inet[]) a;
select abbrev('10.1.0.0/16'::cidr), abbrev('10.0.0.0/8'::cidr), abbrev('192.168.1.0/24'::cidr), set_masklen('192.168.1.5/24', 16), set_masklen('192.168.1.0/24'::cidr, 16), inet_merge('192.168.1.5/24', '192.168.2.5/24'), inet_same_family('10.1.1.1', '::1'), set_masklen('192.168.1.5/24', -1);
select inet_merge('10.1.1.1', '::1'); select set_masklen('10.1.1.1', 40);
select pg_client_encoding(), pg_size_bytes('1 GB'), pg_size_bytes('1.5kB'), pg_size_bytes(' 10 '), pg_size_bytes('-3 MB'); select pg_size_bytes('1 XB'); select pg_size_bytes('abc');
create table calc(t text, d timestamp); create index on calc (translate(t, 'a', 'b')); create index on calc (regexp_replace(t, 'a', 'b')); create index on calc (date_bin('1 day', d, '2000-01-01')); create index on calc (random(1, 3)); create index on calc (age(d));
drop table calc;
