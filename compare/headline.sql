-- The parts of a text that ts_headline shows.
create temp table hl(n int, t text); create temp table hq(k int, q tsquery); create temp table ho(o text);
insert into hl values (1, 'The quick brown fox jumps over the lazy dog and the other quick dogs sleep near the old mill by the river while foxes watch them from the hill behind the quiet village'),
(2,'<html><!-- some comment --><body>Sea view wow <u>foo bar</u> <i>qq</i><a href="http://www.google.com/foo.bar.html" target="_blank">YES &nbsp;</a>ff-bg<script>document.write(15);</script></body></html>'),
(3,'Day after day, day after day, We stuck, nor breath nor motion, As idle as a painted Ship Upon a painted Ocean. Water, water, every where And all the boards did shrink; Water, water, every where, Nor any drop to drink. S. T. Coleridge (1772-1834)'),
(4,''),(5,'one two'),(6,'foo-bar baz http://example.com/fox/dog 3.14 a fox-dog of the 12 dogs, painted');
insert into hq values (1,'fox'),(2,'quick & dog'),(3,'quick <-> brown'),(4,'paint & water'),(5,'(day & drink) | (idl & paint)'),(6,'!nope'),(7,'sea & foo'),(8,'nothing'),(9,'dog <-> sleep | mill'),(10,'fo:*'),(11,'paint <-> ship & !zebra'),(12,''),(13,'dog & dog:*');
insert into ho values (''),('MaxWords=10, MinWords=5'),('MaxFragments=2'),('MaxFragments=3, MaxWords=7, MinWords=3, FragmentDelimiter=" || "'),('HighlightAll=true, StartSel=<<, StopSel=''>>'''),('ShortWord=0,MaxWords=4,MinWords=1'),('MaxFragments=100,MaxWords=5,MinWords=1,ShortWord=1');
select n, k, o, ts_headline('english', t, q, o) from hl, hq, ho order by 1,2,3;
select ts_headline('a b c', 'b'), ts_headline('simple','The Cat','the'::tsquery), ts_headline('x y','x'::tsquery,'StartSel = "<""b"">"');
select ts_headline('a','a'::tsquery,'MaxWords');
select ts_headline('a','a'::tsquery,'Foo=1');
select ts_headline('a','a'::tsquery,'MaxWords=x');
select ts_headline('a','a'::tsquery,'MaxWords=3');
select ts_headline('a','a'::tsquery,'MinWords=0');
select ts_headline('a','a'::tsquery,'ShortWord=-1');
select ts_headline('a','a'::tsquery,'StartSel="a');
