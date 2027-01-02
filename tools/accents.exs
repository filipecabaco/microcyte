# Writes src/extensions/accents.blood: what the extension `unaccent` puts in place of characters.
#
#     elixir tools/accents.exs src/extensions/accents.blood
#
# The table comes from two places only: the Unicode decompositions that Erlang has built in, and the lists below,
# which were written by hand for letters and signs that do not decompose.

signs = [
  # Letters that Unicode takes for letters of their own.
  {"ß", "ss"}, {"ẞ", "SS"}, {"Æ", "AE"}, {"æ", "ae"}, {"Œ", "OE"}, {"œ", "oe"}, {"Ø", "O"}, {"ø", "o"}, {"Đ", "D"}, {"đ", "d"},
  {"Ð", "D"}, {"ð", "d"}, {"Þ", "TH"}, {"þ", "th"}, {"Ł", "L"}, {"ł", "l"}, {"Ħ", "H"}, {"ħ", "h"}, {"ı", "i"}, {"Ŧ", "T"}, {"ŧ", "t"},
  {"ĸ", "q"}, {"Ŋ", "N"}, {"ŋ", "n"}, {"ŉ", "'n"}, {"Ŀ", "L"}, {"ŀ", "l"},
  # The only two of Russian that are often written without their dots.
  {"Ё", "Е"}, {"ё", "е"},
  # Punctuation and signs.
  {"‘", "'"}, {"’", "'"}, {"‚", ","}, {"‛", "'"}, {"“", "\""}, {"”", "\""}, {"„", ",,"}, {"‟", "\""}, {"«", "<<"}, {"»", ">>"}, {"‹", "<"}, {"›", ">"},
  {"‐", "-"}, {"‑", "-"}, {"‒", "-"}, {"–", "-"}, {"—", "-"}, {"―", "-"}, {"−", "-"}, {"\u00AD", "-"}, {"×", "*"}, {"÷", "/"}, {"⁄", "/"}, {"∕", "/"}, {"∖", "\\"},
  {"©", "(C)"}, {"®", "(R)"}, {"℗", "(P)"}, {"¡", "!"}, {"¿", "?"}, {"±", "+/-"}, {"′", "'"}, {"″", "\""}, {"‖", "||"}, {"≪", "<<"}, {"≫", ">>"}, {"∣", "|"}, {"∥", "||"},
  {"、", ","}, {"。", "."}, {"〈", "<"}, {"〉", ">"}, {"《", "<<"}, {"》", ">>"}, {"〔", "["}, {"〕", "]"}, {"〝", "\""}, {"〞", "\""},
  {"₣", "Fr."}, {"₤", "L."}, {"₹", "Rs"}, {"℃", "°C"}, {"℉", "°F"},
  # Two letters that were joined.
  {"Ƣ", "OI"}, {"ƣ", "oi"}, {"ƕ", "hv"}, {"Ꜳ", "AA"}, {"ꜳ", "aa"}, {"Ꜵ", "AO"}, {"ꜵ", "ao"}, {"Ꜷ", "AU"}, {"ꜷ", "au"}, {"Ꜹ", "AV"}, {"ꜹ", "av"}, {"Ꜽ", "AY"}, {"ꜽ", "ay"}, {"Ꝏ", "OO"}, {"ꝏ", "oo"}, {"ᴁ", "AE"}
]

# Latin letters with a hook, a stroke or a tail, and small capitals, by the letter that they are made of.
shapes = [
  {"A", "Ⱥᴀ"}, {"a", "ⱥ"}, {"B", "ɃƁƂʙᴃ"}, {"b", "ƀƃɓ"}, {"C", "ƇȻᴄ"}, {"c", "ƈȼɕ"}, {"D", "ƉƊƋᴅ"}, {"d", "ƌȡɖɗ"}, {"E", "ƐɆᴇ"}, {"e", "ɇɛ"}, {"F", "ƑꞘꜰ"}, {"f", "ƒꞙ"},
  {"G", "ƓꞠɢʛ"}, {"g", "ɠɡꞡ"}, {"H", "ⱧꞪʜ"}, {"h", "ɦⱨ"}, {"I", "ƗƖɪ"}, {"i", "ɨɩ"}, {"J", "Ɉᴊ"}, {"j", "ȷɉʝ"}, {"K", "ƘⱩꝀꝂꝄꞢᴋ"}, {"k", "ƙⱪꝁꝃꝅꞣ"}, {"L", "ȽⱠⱢꝆꝈʟᴌ"}, {"l", "ƚȴⱡꝇꝉɫɬɭ"},
  {"M", "Ɱᴍ"}, {"m", "ɱ"}, {"N", "ƝȠꞐꞤɴ"}, {"n", "ƞȵɲɳꞑꞥ"}, {"O", "Ꝋᴏ"}, {"o", "ⱺꝋ"}, {"P", "ƤⱣꝐꝒꝔᴘ"}, {"p", "ƥꝑꝓꝕᵽ"}, {"Q", "ɊꝖꝘ"}, {"q", "ɋꝗꝙʠ"}, {"R", "ɌⱤꞦʀ"}, {"r", "ɍɼɽɾꞧ"}, {"S", "ⱾꞨꜱ"}, {"s", "ȿʂꞩ"},
  {"T", "ƬƮȾᴛ"}, {"t", "ƫƭȶʈⱦ"}, {"U", "Ʉᴜ"}, {"u", "ʉ"}, {"V", "ƲỼᴠ"}, {"v", "ʋỽⱱⱴ"}, {"W", "Ⱳᴡ"}, {"w", "ⱳ"}, {"Y", "ƳɎỾʏ"}, {"y", "ƴɏỿ"}, {"Z", "ƵȤⱫⱿᴢ"}, {"z", "ƶȥɀⱬʐʑ"}
]

# These keep their look: numbers and letters in circles, squares and small type, and signs whose stroke says the contrary.
kept = [
  0xB2..0xB3, 0xB9..0xB9, 0x37E..0x37E, 0x1FEF..0x1FEF, 0x2070..0x208E, 0x2120..0x2122, 0x2260..0x226F, 0x2460..0x2473, 0x24B6..0x24FF,
  0x3250..0x32BF, 0x1CC00..0x1CCFF, 0x1D7CE..0x1D7FF, 0x1F100..0x1F1FF, 0x1FB00..0x1FBFF
]

# The accents that stand behind their letter go away. The one that is left out is no accent: it says how to join others.
loose = Enum.concat(0x300..0x34E, 0x350..0x36F)

mark? = fn c -> <<c::utf8>> =~ ~r/^\p{M}$/u end
slash = 0x2044

# A character with what belongs to it taken away: the base letter of `é`, and the letters of `ﬁ`. Those of Latin and Greek, and signs of ASCII.
made =
  for c <- Enum.concat(0x80..0xD7FF, 0xE000..0x1FFFF),
      not Enum.any?(kept, &(c in &1)),
      base = [c] |> :unicode.characters_to_nfkd_list() |> Enum.reject(mark?),
      base not in [[c], []],
      Enum.all?(base, &(&1 in 0x21..0x7E or &1 in 0x391..0x3C9 or &1 == slash)) do
    # A fraction is written with the slash that everyone has, and apart from a number before it.
    text = base |> Enum.map(&if(&1 == slash, do: ?/, else: &1)) |> List.to_string()
    {c, if(slash in base, do: " " <> text, else: text)}
  end

by_hand = signs ++ for {to, letters} <- shapes, c <- String.graphemes(letters), do: {c, to}

table =
  (made ++ Enum.map(loose, &{&1, ""}) ++ Enum.map(by_hand, fn {<<c::utf8>>, to} -> {c, to} end))
  |> Map.new()
  |> Enum.sort()

quoted = fn s -> s |> String.replace("\\", "\\\\") |> String.replace("\"", "\\\"") |> String.replace("$", "$$") end

rows =
  table
  |> Enum.map(fn {c, to} -> "(0x#{c |> Integer.to_string(16) |> String.downcase()}, \"#{quoted.(to)}\")" end)
  |> Enum.chunk_every(14)
  |> Enum.map_join("\n", &("    " <> Enum.join(&1, ", ") <> ","))

[to] = System.argv()

File.write!(to, """
namespace microcyte
// Made by tools/accents.exs out of the decompositions of Unicode and a list of its own. Not to be changed by hand.

/// What `unaccent` puts in place of a character, in the order of the characters.
const ACCENTS: [(u32, str); #{length(table)}] = [
#{rows}
]
""")

IO.puts("#{length(table)} characters, #{length(by_hand)} of them by hand")
