\set VERBOSITY verbose
\pset null '(null)'
-- what goes in
select '<a>1</a>'::xml, 'just text'::xml, ''::xml, 'a<b/>c'::xml, '<a x="1" y=''2''/>'::xml, '<!-- c --><a/>'::xml, '<?p i?><a/>'::xml, '<![CDATA[<x>]]>'::xml;
select '<?xml version="1.0"?><a/>'::xml, '<?xml version="1.0" encoding="UTF-8"?><a/>'::xml, '<?xml version="1.1"?><a/>'::xml, '<?xml version="1.0" standalone="yes"?><a/>'::xml;
select '<a:b xmlns:a="http://x"><a:c/></a:b>'::xml, '<é ü="ö">ß</é>'::xml, '<a>&lt;&amp;&#65;&#x42;</a>'::xml, '<!DOCTYPE a><a/>'::xml;
select '<'::xml;
select '<a>'::xml;
select '<a></b>'::xml;
select '<a'::xml;
select '<a b></a>'::xml;
select '<a b=1/>'::xml;
select '<a b="1" b="2"/>'::xml;
select '<a b="<"/>'::xml;
select '&nope;'::xml;
select 'a & b'::xml;
select '<a>&#xZ;</a>'::xml;
select '</a>'::xml;
select '<a><b></a></b>'::xml;
select '<!-- a'::xml;
select '<!-- a -- b -->'::xml;
select '<a b="1"c="2"/>'::xml;
select '<1a/>'::xml;
select E'<a>\n<b>\n</a>'::xml;
select '<a:b/>'::xml;
select '<![CDATA[ x'::xml;
select ']]>'::xml;
select '<?xml version="1.0"?'::xml;
select 'x <?xml version="1.0"?><a/>'::xml;
-- there is no order and no equality
select '<a/>'::xml = '<a/>'::xml;
select distinct '<a/>'::xml;
select '<a/>'::xml order by 1;
select count(*) from (select 1 group by '<a/>'::xml) x;
create temp table ix(x xml); create index on ix(x);
create temp table ixp(x xml primary key);
-- casts
select '<a/>'::xml::text, '<a/>'::text::xml, '<a/>'::varchar::xml, pg_typeof('<a/>'::xml), cast('<a/>' as xml);
select '<a/>'::xml::varchar, '<a/>'::xml::varchar(2);
select 1::xml;
select '<a/>'::xml::json;
select '<a/>'::xml || 'x';
select length('<a/>'::xml);
select array['<a/>'::xml, 'b'], '{<a/>,"<b c=\"1\"/>"}'::xml[];
-- tables
create temp table t(id int primary key, x xml not null default '<d/>', y xml);
insert into t values (1, '<m>foo</m>', null), (2, 'bar', null), (3, '<foobar><baz/></foobar>', '<y/>');
insert into t(id) values (4);
insert into t values (5, '<bad');
insert into t values (6, null);
select * from t order by id;
select x is null, y is not null from t order by id;
update t set y = x where id = 1 returning *;
select to_json(t) from t where id = 1;
select row_to_json(t) from t where id = 3;
select to_jsonb(x) from t where id = 1;
-- functions
select xmlconcat2('<a/>', '<b/>'), xmlconcat2(null, '<b/>'), xmlconcat2('<a/>', null), xmlconcat2(null, null);
select xmlconcat2('<?xml version="1.0"?><a/>', '<?xml version="1.1"?><b/>'), xmlconcat2('<?xml version="1.0"?><a/>', '<b/>');
select xmlconcat('<a/>', '<b/>', 'c'), xmlconcat('<a/>', null), xmlconcat(null, null), xmlconcat(x, y) from t where id < 4 order by id;
select xmlcomment('hi'), xmlcomment('a-b'), xmltext('a < b & "c" > d');
select xmlcomment('a--b');
select xmlcomment('a-');
select xmlagg(x) from (select * from t order by id) t where id < 4;
select xmlagg(x order by id desc) from t where id < 4;
select xmlagg(x) from t where false;
select xml_is_well_formed('<a/>'), xml_is_well_formed('<a>'), xml_is_well_formed('abc'), xml_is_well_formed_document('abc'), xml_is_well_formed_document('<a/>'), xml_is_well_formed_content('abc'), xml_is_well_formed_content('<a>');
select '<a/>'::xml is document, 'abc'::xml is document, '<a/><b/>'::xml is document, 'abc'::xml is not document, null::xml is document;
select xmlparse(content 'abc<a/>'), xmlparse(document '<a/>'), xmlparse(content '  <a/>  ' preserve whitespace), xmlparse(document ' <a/> ' strip whitespace);
select xmlparse(document 'abc');
select xmlparse(document '<a/><b/>');
select xmlparse(content '<a>');
select xmlserialize(content '<a/>'::xml as text), xmlserialize(document '<a/>'::xml as varchar), pg_typeof(xmlserialize(content '<a/>'::xml as varchar));
select xmlserialize(document 'abc'::xml as text);
select xmlserialize(content 'abc'::xml as int);
select xmlelement(name foo), xmlelement(name foo, 'bar'), xmlelement(name foo, xmlattributes(1 as a, 'x"<&' as b)), xmlelement(name foo, xmlattributes('v' as a), 'c', 1, xmlelement(name b), '<&>');
select xmlelement(name "a b", 1), xmlelement(name "1x"), xmlelement(name foo, null), xmlelement(name foo, xmlattributes(null as a)), xmlelement(name "Foo", xmlattributes(id, y)) from t where id = 3;
select xmlelement(name foo, xmlattributes(1 as a, 2 as a));
select xmlelement(name foo, xmlattributes(1 + 1));
select xmlelement(name v, true), xmlelement(name v, '2020-01-02'::date), xmlelement(name v, '2020-01-02 03:04:05'::timestamp), xmlelement(name v, 1.50), xmlelement(name v, array[1,2]), xmlelement(name v, 'abc'::bytea);
select xmlforest('a' as x, 1 as y, null as z), xmlforest(id, x) from t where id = 1;
select xmlforest(1 + 1);
select xmlpi(name php, 'echo 1;'), xmlpi(name php);
select xmlpi(name xml, 'x');
select xmlpi(name php, 'a ?> b');
select xmlroot('<a/>'::xml, version '1.0'), xmlroot('<a/>'::xml, version '1.1', standalone yes), xmlroot('<?xml version="1.1"?><a/>'::xml, version no value), xmlroot('<?xml version="1.0" standalone="yes"?><a/>'::xml, version '1.0', standalone no value), xmlroot('<a/>', version no value, standalone no);
-- finding
select xpath('/a/b', '<a><b>1</b><b c="2">2</b></a>'), xpath('/a/b/text()', '<a><b>1</b><b>2 &amp; 3</b></a>'), xpath('//b/@c', '<a><b>1</b><b c="2">2</b></a>'), xpath('/x', '<a/>');
select xpath('b', '<a><b>1</b></a>'), xpath('/a/*', '<a><b/><c/></a>'), xpath('//c', '<a><b><c/></b><c>1</c></a>'), xpath('/a/b[2]', '<a><b>1</b><b>2</b></a>'), xpath('/a/b[@x="1"]/c', '<a><b x="1"><c>q</c></b><b><c/></b></a>'), xpath('/a/b[c="2"]', '<a><b><c>1</c></b><b><c>2</c></b></a>');
select xpath('/a/b/..', '<a><b>1</b></a>'), xpath('.', '<a><b>1</b></a>'), xpath('/a/b[last()]', '<a><b>1</b><b>2</b></a>'), xpath('/', '<a/>'), xpath('/a/b | /a/c', '<a><c/><b/></a>');
select xpath('count(/a/b)', '<a><b>1</b><b>2</b></a>'), xpath('string(/a/b)', '<a><b>1</b><b>2</b></a>'), xpath('/a/b = "1"', '<a><b>1</b></a>');
select xpath('/n:a/n:b', '<a xmlns="http://x"><b>1</b></a>', array[array['n', 'http://x']]), xpath('/a', '<a xmlns="http://x"/>'), xpath('//n:b/text()', '<q:a xmlns:q="http://x"><q:b>z</q:b></q:a>', '{{n,http://x}}');
select xpath('', '<a/>');
select xpath('/a[', '<a/>');
select xpath('/a', 'abc');
select xpath('/n:a', '<a/>');
select xpath_exists('/a/b', '<a><b/></a>'), xpath_exists('/a/c', '<a><b/></a>'), xpath_exists('/a', null), xmlexists('/a/b' passing '<a><b/></a>'), xmlexists('//c' passing by value '<a/>'), xmlexists('/a/b' passing by ref '<a><b/></a>' by ref);
-- as a table
select * from xmltable('/r/i' passing '<r><i id="1"><n>x</n></i><i id="2"/></r>' columns id int path '@id', n text path 'n' default 'none', o for ordinality, m text);
select * from xmltable('/r/i' passing ('<r><i><a>1</a><b>x</b></i><i><a>2</a><b/></i></r>'::xml) columns a int, b text, c int path 'a', whole xml path '.', d xml path 'b', e text path 'a/text()');
select * from xmltable('/r/i' passing '<r><i/></r>' columns a int path 'a' not null);
select * from xmltable('/r/i' passing '<r><i><a>x</a></i></r>' columns a int path 'a');
select * from xmltable('/r/i' passing '<r><i><a>1</a><a>2</a></i></r>' columns a int path 'a');
select * from xmltable('/r/i' passing '<r><i><a>1</a><a>2</a></i></r>' columns a xml path 'a');
select * from xmltable(xmlnamespaces('http://x' as n), '/n:r/n:i' passing '<r xmlns="http://x"><i>1</i></r>' columns v int path '.');
select t.id, q.* from t, xmltable('/foobar' passing t.x columns baz text path 'baz' default 'd') q where id = 3;
select * from (select ''::xml as data) _, xmltable('' passing data columns id int path '@id', premier_name text path 'PREMIER_NAME' default 'not specified');
create temp view v as select * from (select '<a id="3"/>'::xml as data) _, xmltable('/a' passing data columns id int path '@id', premier_name text path 'PREMIER_NAME' default 'not specified');
select * from v;
\d+ v
create temp view w as select xmlelement(name a, xmlattributes(id as b), x) as e, xmlforest(id as q, y) as f, xmlconcat(x, y) as c, x is document as d, xmlparse(content 'a') as p, xmlserialize(content x as text) as s, xmlpi(name u, 'v') as i, xmlroot(x, version '1.0', standalone yes) as r, xmlexists('/a' passing x) as h from t;
\d+ w
-- domains, functions and aggregates
create schema if not exists xm; create domain xm."text/xml" as pg_catalog.xml;
create function xm.one() returns xm."text/xml" language sql as $$ select '<my-xml-tag/>'::xm."text/xml" $$;
select xm.one();
create table xm.t(id int, x xml); insert into xm.t values (1, 'a'), (2, '<b/>');
create function xm.two(s xml, n xm.t) returns xml language sql as $$ select xmlconcat2(s, n.x) $$;
create aggregate xm.agg(xm.t) (stype = xml, sfunc = xm.two);
select xm.agg(t) from xm.t t;
show xmloption;
set xmloption = content;
select oid, typname, typlen, typcategory, typarray, typinput from pg_type where typname in ('xml', '_xml') order by 1;
\d t
drop schema xm cascade;
