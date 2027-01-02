# elixir compare/markup.exs MICROCYTE_PORT POSTGRES_PORT USER [HOW_MANY] [SEED]
# Gives the same random XML, most of it broken, and random XPath to both, and shows where the answers differ.
Mix.install([{:postgrex, "~> 0.22"}])

defmodule Markup do
  @pieces ["<a>", "</a>", "<b x='1'>", "</b>", "<c/>", "<c y=\"2\" z='3'/>", "text", " ", "\n", "&amp;", "&lt;", "&#65;", "&#x42;", "&#0;", "&nope;", "&", "<", ">", "\"", "'", "<!-- c -->", "<!--", "-->", "--", "<![CDATA[x]]>", "<![CDATA[", "]]>",
           "<?p i?>", "<?p", "?>", "é", "<é>", "</é>", "=", "/", "<a", "x='1'", "<n:a xmlns:n='u:v'>", "</n:a>", "<n:b/>", "1", "2.5", "<a>1</a>", "<b>2</b>", "<a x='<'/>", "<1/>", "<?xml version='1.0'?>", "\t", "xmlns='u:w'"]
  @steps ["a", "b", "c", "*", "@x", "@*", ".", "..", "text()", "node()", "comment()", "n:a", "a[1]", "b[last()]", "*[@x]", "*[position()<3]", "a[text()='1']", "*[name()='b']", "descendant::a", "following-sibling::*", "preceding-sibling::*", "ancestor::*", "parent::a",
          "self::a", "attribute::x", "*[2]", "b[a]", "a[not(b)]", "*[count(*)>1]", "a[1][1]", "descendant-or-self::*", "following::*", "preceding::*", "*[. = '2']", "*[contains(., '1')]"]
  @calls ["count(P)", "string(P)", "sum(P)", "name(P)", "local-name(P)", "boolean(P)", "number(P)", "string-length(P)", "normalize-space(P)", "P | P", "P = P", "P = '1'", "P > 1", "count(P) + 1", "count(P) * 2 - 1", "count(P) div 2", "count(P) mod 2", "-count(P)", "not(P)",
          "concat(P, '-', P)", "substring(P, 2)", "substring(P, 1, 1)", "substring-before(P, '.')", "substring-after(P, '.')", "translate(P, '12', 'ab')", "starts-with(P, '1')", "floor(P)", "ceiling(P)", "round(P)", "true()", "P and P", "P or P", "1 = 1", "'x'", "1 div 0", "P[", "P]", "P/", "foo(P)", "P P", "(P)[1]", "(P"]

  def tree(0), do: Enum.random(["", "1", "2", "2.5", "x", "é", "&amp;", "<!--k-->", "<c/>"])
  def tree(deep) do
    for _ <- 1..Enum.random(1..3), into: "" do
      name = Enum.random(~w(a b c n:a))
      own = Enum.random(["", "", " x='1'", " y=\"q\" x='2'"])
      "<#{name}#{own}>#{tree(Enum.random(0..(deep - 1)))}</#{name}>"
    end
  end
  def whole, do: "<r xmlns:n='u:v'>#{tree(3)}</r>"
  def broken do
    if :rand.uniform() < 0.5 do
      Enum.map_join(1..Enum.random(1..8), fn _ -> Enum.random(@pieces) end)
    else
      s = whole()
      at = Enum.random(0..String.length(s))
      {h, t} = String.split_at(s, at)
      h <> Enum.random(["" | @pieces]) <> String.slice(t, Enum.random(0..3)..-1//1)
    end
  end
  def path, do: Enum.random(["/", "//", "", "/r/", "//a/"]) <> Enum.map_join(1..Enum.random(1..3), Enum.random(["/", "/", "//"]), fn _ -> Enum.random(@steps) end)
  def route, do: if(:rand.uniform() < 0.5, do: path(), else: Regex.replace(~r/P/, Enum.random(@calls), fn _ -> path() end))

  def ask(c, {sql, args}) do
    case Postgrex.query(c, sql, args) do
      {:ok, r} -> {:ok, r.rows}
      {:error, %{postgres: %{pg_code: code, message: m} = e}} -> {:error, code, m, e[:detail]}
      {:error, e} -> {:broken, Exception.message(e)}
    end
  end
  def case_ do
    case Enum.random(1..3) do
      1 -> {"select $1::text::xml::text, xml_is_well_formed_document($1::text)", [broken()]}
      2 -> {"select xpath($1::text, $2::text::xml, array[array['n','u:v']])::text", [route(), whole()]}
      3 -> {"select xml_is_well_formed_document($1::text), xml_is_well_formed_content($1::text)", [broken()]}
    end
  end
  def run([mine, real, user | rest]) do
    {many, seed} = case Enum.map(rest, &String.to_integer/1) do [] -> {2000, 1}; [n] -> {n, 1}; [n, s] -> {n, s} end
    :rand.seed(:exsss, {seed, 2, 3})
    [a, b] = for p <- [mine, real] do
      {:ok, c} = Postgrex.start_link(hostname: "127.0.0.1", port: String.to_integer(p), username: user, database: user, backoff_type: :stop, show_sensitive_data_on_connection_error: true)
      c
    end
    cases = for _ <- 1..many, do: case_()
    all = for x <- cases, do: {x, ask(a, x), ask(b, x)}
    differ = Enum.filter(all, fn {_, p, q} -> p != q end)
    answers = Enum.count(all, fn {_, _, q} -> elem(q, 0) == :ok end)
    refused = Enum.count(differ, fn {_, p, _} -> match?({:error, "0A000", _, _}, p) end)
    serious = Enum.reject(differ, fn {_, p, q} -> match?({:error, "0A000", _, _}, p) or (match?({:error, _, _, _}, p) and match?({:error, _, _, _}, q) and elem(p, 1) == elem(q, 1)) end)
    for {{_, args}, p, q} <- Enum.take(serious, 25), do: IO.puts("#{inspect(args)}\n  microcyte #{inspect(p)}\n  postgres  #{inspect(q)}")
    if System.get_env("ERRORS"), do: Enum.each(Enum.take(differ -- serious, 40), fn {{_, args}, p, q} -> IO.puts("#{inspect(args)}\n  microcyte #{inspect(p)}\n  postgres  #{inspect(q)}") end)
    IO.puts("#{many} tried, #{answers} with an answer, #{length(serious)} differ; #{refused} not supported, #{length(differ) - length(serious) - refused} with other words in the error")
  end
end

Markup.run(System.argv())
