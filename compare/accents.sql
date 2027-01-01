-- The extensions unaccent and fuzzystrmatch.
create extension if not exists unaccent; create extension if not exists fuzzystrmatch;
select unaccent('Hôtel de la Mer, ÀÉÎ ½ “q” Łódź ﬁ ß Æ xyz'), unaccent(''), unaccent('plain'), unaccent(null), unaccent('unaccent','é'), unaccent('日本é');
select count(*), md5(string_agg(unaccent(chr(i)) || ',', '' order by i)) from generate_series(1,55295) i;
select count(*), md5(string_agg(unaccent(chr(i)) || ',', '' order by i)) from generate_series(57344,130000) i;
select ts_lexize('unaccent','Hôtel'), ts_lexize('unaccent','Hotel');
create text search configuration fr9 (copy = english);
alter text search configuration fr9 alter mapping for hword, hword_part, word with unaccent, english_stem;
select to_tsvector('fr9','Hôtels de la Mer été'), to_tsvector('fr9','Hôtel') @@ to_tsquery('fr9','Hotels'), ts_headline('fr9','Les Hôtels ici', to_tsquery('fr9','hotel'));
select * from ts_debug('fr9','Hôtels ok');
\dF+ fr9
select dictname, dictinitoption from pg_ts_dict where dictname = 'unaccent';
create function f_unaccent(text) returns text language sql immutable strict parallel safe as $$ select public.unaccent('public.unaccent', $1) $$;
create table ua(id int, name text);
create index ua_i on ua (f_unaccent(name));
create index ua_j on ua (unaccent(name));
insert into ua values (1,'Café'),(2,'Cafe');
select id from ua where f_unaccent(name) = 'Cafe' order by 1;
select levenshtein('GUMBO','GAMBOL'), levenshtein('GUMBO','GAMBOL',2,1,1), levenshtein('',''), levenshtein('','abc'), levenshtein('abc',''), levenshtein('héé','hee'), levenshtein('kitten','sitting',3,1,5);
select a, b, m, levenshtein_less_equal(a,b,m), levenshtein_less_equal(a,b,2,1,1,m), levenshtein(a,b,2,1,1) from (values ('extensive','exhaustive'),('abc','xyzabcd'),('aaaa','bb'),('','abcd'),('same','same'),('sunday','saturday')) v(a,b), generate_series(-1,9) m order by 1,2,3;
select levenshtein(repeat('a',256),'b');
select w, soundex(w), difference(w,'Anne') from (values ('Anne'),('Andrew'),('Margaret'),('hello world!'),('Tymczak'),('Pfister'),('Ashcraft'),('123'),('1a2b'),('x'),('Robert'),('AAB B')) v(w);
drop table ua; drop function f_unaccent(text);
drop text search configuration fr9;
drop extension unaccent; drop extension fuzzystrmatch;
