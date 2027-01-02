# elixir compare/stems.exs MICROCYTE_PORT POSTGRES_PORT USER [WORDS_PER_LANGUAGE] [SEED] [LANGUAGE=FILE ...]
# Asks both for the stems of made-up words, which are put together from pieces that the rules are about, and of the words in
# files if there are any, one on each line.
Mix.install([{:postgrex, "~> 0.22"}])

defmodule Stems do
  @pieces %{
    "english" => ~w(b c d f g h l m n p r s t v y a e i o u st th qu gener commun run hop lov skie ing ed ly s es ies ied ation ational izer fulness ousness iveness biliti logi li ement ment ion ive ize ful ness al able 's ss ll ee),
    "french" => ~w(b c d f g j l m n p qu r s t v y a e i o u é è ê à â î ï ë ô û ù ç œ par col tap ni eux euse ance iqUe isme able iste atrice ateur ation logie usion ution ence ement ité if ive eaux aux issement amment emment ment ir ira issait is it ions ées er era aIent ais ait ant asse ion ier ière enn onn ett ell eill ic abil iv at eus gu),
    "german" => ~w(b c d f g h k l m n p qu r s t w z a e i o u y ä ö ü ß ae ue oe sch ch ei eu au em ern er en es niss nisse st est end ung ig ik isch lich heit keit ge ver be)
  }
  def run([mine, real, user | rest]) do
    {files, numbers} = Enum.split_with(rest, &(&1 =~ "="))
    [many, seed] = Enum.map(numbers, &String.to_integer/1) ++ Enum.drop([10_000, 1], length(numbers))
    :rand.seed(:exsss, seed)
    [a, b] = for p <- [mine, real] do
      {:ok, c} = Postgrex.start_link(hostname: "127.0.0.1", port: String.to_integer(p), username: user, database: user)
      c
    end
    made = for {l, ps} <- @pieces, do: {l, for(_ <- 1..many, do: Enum.map_join(1..Enum.random(1..5), fn _ -> Enum.random(ps) end) |> String.downcase())}
    given = for f <- files, [l, path] = String.split(f, "=", parts: 2), do: {l, path |> File.read!() |> String.split("\n", trim: true)}
    bad = for {l, words} <- made ++ given do
      pairs = words |> Enum.uniq() |> Enum.chunk_every(2000) |> Enum.flat_map(fn ws -> Enum.zip([ws, stems(a, l, ws), stems(b, l, ws)]) end)
      wrong = Enum.filter(pairs, fn {_, x, y} -> x != y end)
      for {w, x, y} <- Enum.take(wrong, 15), do: IO.puts("#{l} #{w}: microcyte #{x}, postgres #{y}")
      IO.puts("#{l}: #{length(pairs)} words, #{length(wrong)} differ")
      length(wrong)
    end
    if Enum.sum(bad) > 0, do: System.halt(1)
  end
  defp stems(c, l, ws), do: Postgrex.query!(c, "select ts_lexize($1::text::regdictionary, w)::text from unnest($2::text[]) with ordinality x(w, n) order by n", ["#{l}_stem", ws]).rows |> List.flatten()
end

Stems.run(System.argv())
