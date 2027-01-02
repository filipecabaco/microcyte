-- types without an order or an equality
\set VERBOSITY verbose
select distinct '{}'::json;
select distinct on (1) '{}'::json;
select '{}'::json order by 1;
select '{}'::json as x order by x;
select '{}'::json union select '{}';
select '{}'::json union all select '{}';
select '{}'::json intersect select '{}';
(select '{}'::json union all select '{}') order by 1;
select distinct x from (values ('<a/>'::xml)) v(x);
select count(distinct x) from (values ('<a/>'::xml)) v(x);
select x from (values ('<a/>'::xml)) v(x) group by x;
select array_agg(x order by x) from (values ('<a/>'::xml)) v(x);
select row_number() over (order by x) from (values ('<a/>'::xml)) v(x);
select distinct array['<a/>'::xml];
select * from (values ('<a/>'::xml)) v(x) join (values ('<a/>'::xml)) w(x) using (x);
select * from (values ('<a/>'::xml)) v(x) where x in ('<a/>');
select min(x) from (values ('<a/>'::xml)) v(x);
select row('<a/>'::xml) = row('<a/>'::xml);
select distinct v from (values ('<a/>'::xml)) v(x);
