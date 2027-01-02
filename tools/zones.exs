# Writes src/types/zone_data.blood: what the clocks of each time zone of the IANA did and will do.
#
#     curl -O https://data.iana.org/time-zones/releases/tzdata2026f.tar.gz && tar -xzf tzdata2026f.tar.gz -C SOURCE
#     cd SOURCE && zic -b slim -d COMPILED africa antarctica asia australasia europe northamerica southamerica etcetera factory backward
#     elixir tools/zones.exs COMPILED 2026f src/types/zone_data.blood
#
# The data of the IANA is in the public domain.

defmodule Zones do
  def run([dir, release, file]) do
    zones = for f <- Path.wildcard(dir <> "/**"), File.regular?(f), do: {Path.relative_to(f, dir), read(File.read!(f))}
    zones = Enum.sort_by(zones, fn {name, _} -> String.downcase(name) end)
    bodies = zones |> Enum.map(&elem(&1, 1)) |> Enum.uniq()
    rules = bodies |> Enum.map(& &1.rule) |> Enum.uniq()
    times = bodies |> Enum.flat_map(fn b -> Enum.map(b.turns, &elem(&1, 0)) end) |> Enum.uniq() |> Enum.sort()
    clocks = bodies |> Enum.flat_map(fn b -> [b.first | Enum.map(b.turns, &elem(&1, 1))] ++ Enum.take(b.rule, 2) end) |> Enum.uniq() |> Enum.sort()
    # A turn is the place of its time and of its clock in one number.
    {time_at, clock_at, rule_at} = {places(times), places(clocks), places(rules)}
    true = length(times) < 65_536 and length(clocks) < 65_536

    {turns, where} =
      Enum.reduce(bodies, {[], {%{}, 0}}, fn b, {all, {where, at}} ->
        mine = for {t, c} <- b.turns, do: time_at[t] * 65_536 + clock_at[c]
        {[mine | all], {Map.put(where, b, {at, length(mine), clock_at[b.first], rule_at[b.rule]}), at + length(mine)}}
      end)

    turns = turns |> Enum.reverse() |> List.flatten()
    where = elem(where, 0)

    File.write!(file, """
    namespace microcyte
    // Made by tools/zones.exs out of release #{release} of the time zones of the IANA. Not to be changed by hand.

    /// How far clocks were ahead of UTC in seconds, whether that was daylight saving time, and its short name.
    const ZONE_CLOCKS: [(i32, bool, str); #{length(clocks)}] = [
    #{rows(clocks, fn {ahead, dst, name} -> "(#{ahead}, #{dst}, #{inspect(name)})" end)}
    ]
    /// All the seconds since 1970 at which any clock was changed.
    const ZONE_TIMES: [i64; #{length(times)}] = [
    #{rows(times, &to_string/1)}
    ]
    /// The changes of each zone: the place of the time above 16 bits for the clock that is right from then on.
    const ZONE_TURNS: [u32; #{length(turns)}] = [
    #{rows(turns, &to_string/1)}
    ]
    /// What goes on after the last change: the usual clock and the other one, and when the other one begins and ends, each as a
    /// month, the week of it, the day of that, and the seconds from midnight. A month of 0 means that there is no other one.
    const ZONE_RULES: [[i32; 10]; #{length(rules)}] = [
    #{rows(rules, fn [a, b | rest] -> "[#{Enum.join([clock_at[a], clock_at[b] | rest], ", ")}]" end)}
    ]
    /// Each zone in the order of its name in small letters: where its changes begin and how many there are, the clock before the
    /// first one, and the rule after the last.
    const ZONE_NAMES: [(str, u32, u32, u16, u16); #{length(zones)}] = [
    #{rows(zones, fn {name, b} -> {at, many, first, rule} = where[b]; "(#{inspect(name)}, #{at}, #{many}, #{first}, #{rule})" end)}
    ]
    """)
  end

  defp places(all), do: all |> Enum.with_index() |> Map.new()

  defp rows(all, shown) do
    all
    |> Enum.map(&(shown.(&1) <> ","))
    |> Enum.chunk_while("", fn x, line -> if String.length(line) + String.length(x) > 200, do: {:cont, line, x}, else: {:cont, if(line == "", do: x, else: line <> " " <> x)} end, &{:cont, &1, ""})
    |> Enum.map_join("\n", &("    " <> &1))
  end

  # The second part of such a file, which has times of 64 bits.
  defp read(<<"TZif", _, _::binary-15, counts::binary-24, rest::binary>>) do
    <<utc::32, std::32, leap::32, times::32, types::32, chars::32>> = counts
    skip = times * 5 + types * 6 + chars + leap * 8 + std + utc
    <<_::binary-size(^skip), "TZif", _::binary-16, utc::32, std::32, leap::32, times::32, types::32, chars::32, rest::binary>> = rest
    {a, b, c} = {times * 8, types * 6, leap * 12 + std + utc}
    <<at::binary-size(^a), which::binary-size(^times), kinds::binary-size(^b), names::binary-size(^chars), _::binary-size(^c), "\n", rule::binary>> = rest
    clocks = for <<ahead::signed-32, dst, i <- kinds>>, do: {ahead, dst == 1, names |> binary_part(i, chars - i) |> String.split("\0") |> hd()}
    turns = Enum.zip(for(<<t::signed-64 <- at>>, do: t), for(<<i <- which>>, do: Enum.at(clocks, i)))
    %{first: hd(clocks), turns: turns, rule: rule(String.trim(rule))}
  end

  # `EST5EDT,M3.2.0,M11.1.0`: the names say how far they are behind.
  defp rule(s) do
    [clocks | dates] = String.split(s, ",")
    name = "(?:<([^>]+)>|([A-Za-z]+))"
    offset = "([-+]?[0-9:]+)"

    found = Regex.run(~r/^#{name}#{offset}(?:#{name}#{offset}?)?$/, clocks)
    [_, a, b, off, c, d, other] = found ++ List.duplicate("", 7 - length(found))
    ahead = -seconds(off)
    usual = {ahead, false, a <> b}

    if c <> d == "" do
      [usual, usual | List.duplicate(0, 8)]
    else
      [from, to] = Enum.map(dates, &date/1)
      # In Ireland the other one is the winter.
      [usual, {if(other == "", do: ahead + 3600, else: -seconds(other)), true, c <> d}] ++ from ++ to
    end
  end

  defp date("M" <> s) do
    [day | time] = String.split(s, "/")
    Enum.map(String.split(day, "."), &String.to_integer/1) ++ [case time do [t] -> seconds(t); [] -> 7200 end]
  end

  defp seconds("-" <> s), do: -seconds(s)
  defp seconds("+" <> s), do: seconds(s)
  defp seconds(s), do: s |> String.split(":") |> Enum.zip([3600, 60, 1]) |> Enum.map(fn {n, unit} -> String.to_integer(n) * unit end) |> Enum.sum()
end

Zones.run(System.argv())
