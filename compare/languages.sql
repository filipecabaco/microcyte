-- text search in French and German
select to_tsvector('french', 'C''est un peu comme si l''impossible était amusant et juste à faire'), to_tsvector('german', 'Es ist eine Art von Spaß, das Unmögliche zu machen');
select to_tsquery('french', 'impossible & amusants'), plainto_tsquery('german', 'Die Kinder spielten in den Häusern'), websearch_to_tsquery('french', '"les chevaux blancs" -noirs or maison'), phraseto_tsquery('german', 'Art Spaß');
select to_tsvector('french', 'Les chevaux mangent des pommes') @@ to_tsquery('french', 'cheval & pomme'), to_tsvector('german', 'viele Häuser') @@ to_tsquery('german', 'Haus');
select ts_headline('french', 'Les chevaux blancs mangent des pommes', to_tsquery('french', 'cheval & pomme'));
select ts_lexize('french_stem', w), ts_lexize('german_stem', w) from unnest(array['', 'a', 'é', 'ß', 'un', 'und', 'straße', 'œuvres', 'naïve', 'œ', 'qu''', 'l''', 'l''œil', 'aquae', 'ue', '日本語', 'Bäume', 'neue', 'x''']) w;
create text search dictionary fr_all (template = snowball, language = french);
create text search dictionary de_simple (template = simple, stopwords = german);
create text search dictionary en_fr (template = snowball, language = english, stopwords = french);
select ts_lexize('fr_all', 'les'), ts_lexize('de_simple', 'Und'), ts_lexize('de_simple', 'Bäume'), ts_lexize('en_fr', 'running'), ts_lexize('en_fr', 'les'), ts_lexize('en_fr', 'the');
drop text search dictionary fr_all; drop text search dictionary de_simple; drop text search dictionary en_fr;
set default_text_search_config = 'french';
select to_tsvector('des maisons'), 'maisons' @@ 'maison';
reset default_text_search_config;
select ts_debug('german', 'Die Häuser');
