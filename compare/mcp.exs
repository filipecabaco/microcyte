# Speaks to `microcyte mcp` as an agent's program does, and checks what its tools do and refuse.
#
#     elixir compare/mcp.exs PROGRAM 5520
#
# Uses three ports from the given one on, and a new directory each time.

defmodule Agent0 do
  @modern %{"io.modelcontextprotocol/protocolVersion" => "2026-07-28", "io.modelcontextprotocol/clientCapabilities" => %{}}
  def start(program, args) do
    port = Port.open({:spawn_executable, program}, [:binary, :exit_status, {:line, 10_000_000}, args: ["mcp" | args]])
    port
  end

  def raw(port, line) do
    Port.command(port, line <> "\n")
    hear(port)
  end

  def hear(port, so_far \\ "") do
    receive do
      {^port, {:data, {:eol, line}}} -> JSON.decode!(so_far <> line)
      {^port, {:data, {:noeol, part}}} -> hear(port, so_far <> part)
      {^port, {:exit_status, n}} -> {:ended, n}
    after
      90_000 -> :silent
    end
  end

  def ask(port, method, params \\ %{}, id \\ 1), do: raw(port, JSON.encode!(%{jsonrpc: "2.0", id: id, method: method, params: params}))
  def modern(port, method, params \\ %{}), do: ask(port, method, Map.put(params, "_meta", @modern))

  def call(port, tool, args) do
    case modern(port, "tools/call", %{name: tool, arguments: args}) do
      %{"result" => %{"isError" => false, "content" => [%{"text" => t}]}} -> {:ok, JSON.decode!(t)}
      %{"result" => %{"isError" => true, "content" => [%{"text" => t}]}} -> {:error, t}
      %{"error" => e} -> {:refused, e["code"], e["message"]}
      other -> other
    end
  end

  def stop(port), do: Port.close(port)
end

defmodule Checks do
  import Agent0

  def run([program, first]) do
    first = String.to_integer(first)
    base = Path.join(System.tmp_dir!(), "microcyte-mcp-#{System.system_time(:microsecond)}")
    File.mkdir_p!(base)
    dir = Path.join(base, "data")

    {words, 1} = System.cmd(program, ["mcp", "--dir", dir], stderr_to_stdout: true)
    ok("nothing is made without --write", words =~ "there are no databases" and not File.exists?(dir))

    w = start(program, ["--dir", dir, "--write"])
    protocol(w)
    writing(w)
    r = start(program, ["--dir", dir])
    reading(r, w)
    waits(w)
    two(program, dir)
    server(program, dir, first, w, r)
    passwords(program, base, first + 1)
    stop(w)
    stop(r)
    failed = Process.get(:failed, 0)
    IO.puts("#{Process.get(:done, 0)} checks, #{failed} failed")
    if failed > 0, do: System.halt(1)
  end

  defp ok(what, true), do: (Process.put(:done, Process.get(:done, 0) + 1); what)
  defp ok(what, got), do: (Process.put(:done, Process.get(:done, 0) + 1); Process.put(:failed, Process.get(:failed, 0) + 1); IO.puts("FAILED #{what}: #{inspect(got, limit: 40, printable_limit: 1500)}"))
  defp same(what, got, wanted), do: ok(what, got == wanted or {got, :wanted, wanted})
  defp says(what, {:error, t}, words), do: ok(what, String.contains?(t, words) or t)
  defp says(what, got, _), do: ok(what, {:no_error, got})

  defp protocol(w) do
    d = modern(w, "server/discover")["result"]
    ok("discover", match?(%{"resultType" => "complete", "supportedVersions" => ["2026-07-28"], "capabilities" => %{"tools" => _}, "ttlMs" => _, "cacheScope" => _, "instructions" => _, "_meta" => %{"io.modelcontextprotocol/serverInfo" => %{"name" => "microcyte"}}}, d) or d)
    old = ask(w, "initialize", %{protocolVersion: "2025-06-18", capabilities: %{}, clientInfo: %{name: "t", version: "1"}}, "abc")
    ok("initialize", match?(%{"id" => "abc", "result" => %{"protocolVersion" => "2025-06-18", "serverInfo" => %{"version" => _}}}, old) and not is_map_key(old["result"], "resultType") or old)
    same("an unknown older version", ask(w, "initialize", %{protocolVersion: "1999-01-01"})["result"]["protocolVersion"], "2025-11-25")
    Port.command(w, ~s({"jsonrpc":"2.0","method":"notifications/initialized"}\n\n))
    same("ping, and no answer to a notification", ask(w, "ping", %{}, 7), %{"jsonrpc" => "2.0", "id" => 7, "result" => %{}})
    e = ask(w, "tools/list", %{"_meta" => %{"io.modelcontextprotocol/protocolVersion" => "1900-01-01"}})["error"]
    ok("another version", match?(%{"code" => -32022, "data" => %{"supported" => ["2026-07-28"], "requested" => "1900-01-01"}}, e) or e)
    names = for t <- ask(w, "tools/list")["result"]["tools"], do: t["name"]
    same("tools", names, ~w(list_databases describe query execute create_database restore_database drop_database))
    same("no JSON", raw(w, "{nope")["error"]["code"], -32700)
    same("a list", raw(w, "[]")["error"]["code"], -32600)
    same("no such method", ask(w, "resources/list")["error"]["code"], -32601)
    same("no such tool", ask(w, "tools/call", %{name: "x"})["error"]["code"], -32602)
    broken = raw(w, ~S({"jsonrpc":"2.0","id":9,"method":"tools/call","params":{"name":"query","arguments":{"database":"postgres","sql":"select '\u0000'"}}}))
    ok("a zero byte keeps the number of the request", match?(%{"id" => 9, "error" => %{"code" => -32602}}, broken) or broken)
    # Input that comes in pieces.
    Port.command(w, ~s({"jsonrpc":"2.0","id":3,))
    Process.sleep(50)
    same("in pieces", raw(w, ~s("method":"ping"}))["id"], 3)
  end

  defp writing(w) do
    same("create", call(w, "create_database", %{name: ~s(shop "1")}), {:ok, %{"created" => ~s(shop "1")}})
    says("twice", call(w, "create_database", %{name: ~s(shop "1")}), "already exists")
    db = ~s(shop "1")
    sql = """
    create type state as enum ('new', 'paid');
    create table orders(id int generated always as identity primary key, state state not null default 'new', total numeric(10,2), data jsonb, note text);
    comment on column orders.total is 'in euro';
    create index on orders(total);
    create view paid as select id from orders where state = 'paid';
    create function twice(n int) returns int language sql as 'select n * 2';
    insert into orders(total, data, note) values (1.50, '{"a": [1, 2]}', E'two\\nlines "ü"'), (2, null, null);
    """
    {:ok, %{"statements" => all}} = call(w, "execute", %{database: db, sql: sql})
    same("several statements", List.last(all), %{"command" => "INSERT 0 2"})
    same("rows", call(w, "query", %{database: db, sql: "select id, state, total, data, note, id > 1 as big from orders order by id"}),
      {:ok, %{"columns" => ~w(id state total data note big), "row_count" => 2,
         "rows" => [[1, "new", 1.5, %{"a" => [1, 2]}, "two\nlines \"ü\"", false], [2, "new", 2.0, nil, nil, true]]}})
    same("values", call(w, "query", %{database: db, sql: "select $1::int + 1, $2::text, $3::bool, $4::text", params: [41, "'; drop table orders; --", true, nil]}),
      {:ok, %{"columns" => ["?column?", "text", "bool", "text"], "row_count" => 1, "rows" => [[42, "'; drop table orders; --", true, nil]]}})
    same("returning", call(w, "execute", %{database: db, sql: "update orders set note = $1 where id = 2 returning id", params: ["x"]}),
      {:ok, %{"command" => "UPDATE 1", "columns" => ["id"], "rows" => [[2]], "row_count" => 1}})
    {:ok, %{"objects" => [orders, paid, state, twice]}} = call(w, "describe", %{database: db})
    same("a table", orders["table"], "public.orders")
    same("its columns", orders["columns"], ["id integer not null generated always as identity", "state state not null default 'new'::state", "total numeric(10,2) -- in euro", "data jsonb", "note text"])
    same("its constraints", orders["constraints"], ["orders_pkey PRIMARY KEY (id)"])
    same("its indexes", orders["indexes"], ["CREATE INDEX orders_total_idx ON public.orders USING btree (total)"])
    ok("a view", paid["view"] == "public.paid" and paid["definition"] =~ "paid")
    same("an enum", state, %{"enum" => "public.state", "values" => ["new", "paid"]})
    same("a function", twice, %{"function" => "public.twice(n integer)", "returns" => "integer"})
    ok("one table", match?({:ok, %{"objects" => [%{"table" => "public.orders"}]}}, call(w, "describe", %{database: db, table: "public.orders"})))
    says("no such table", call(w, "describe", %{database: db, table: "nope"}), "no table or view")
    says("where an error is", call(w, "query", %{database: db, sql: "select 'ü', nope from orders"}), "ERROR 42703: column \"nope\" does not exist\nAT: character 13, before: nope from orders")
    says("all or nothing", call(w, "execute", %{database: db, sql: "insert into orders(total) values (9); select 1/0"}), "22012")
    same("nothing", rows(w, db, "select count(*) from orders"), [[2]])
    says("no such database", call(w, "query", %{database: "nope", sql: "select 1"}), "list_databases")
    says("input", call(w, "execute", %{database: db, sql: "copy orders(note) from stdin"}), "use INSERT")
    ok("output", match?({:ok, %{"notices" => ["COPY TO STDOUT" <> _]}}, call(w, "execute", %{database: db, sql: "copy orders to stdout"})))
    says("something missing", call(w, "query", %{sql: "select 1"}), "`database` is missing")
    says("something else", call(w, "query", %{database: db, sql: 5}), "has to be text")

    {:ok, many} = call(w, "query", %{database: db, sql: "select n from generate_series(1, 5000) n"})
    ok("100 rows", many["row_count"] == 100 and many["truncated"] =~ "max_rows")
    {:ok, few} = call(w, "query", %{database: db, sql: "select n from generate_series(1, 3) n", max_rows: 3})
    ok("as many as there are", few["row_count"] == 3)
    {:ok, wide} = call(w, "query", %{database: db, sql: "select repeat('ü', 3000) from generate_series(1, 200)", max_rows: 1000})
    ok("long values", wide["row_count"] < 40 and wide["cut"] =~ "substring" and wide["truncated"] != nil and String.length(hd(hd(wide["rows"]))) < 2100)
    {:ok, odd} = call(w, "execute", %{database: db, sql: "select 'NaN'::float8, 'Infinity'::float8, -1.5::float4, 9007199254740993::int8, '{1,2}'::int[]"})
    same("numbers", odd["rows"], [["NaN", "Infinity", -1.5, 9_007_199_254_740_993, "{1,2}"]])

    same("copy", call(w, "create_database", %{name: "before", from: db}), {:ok, %{"created" => "before"}})
    call(w, "execute", %{database: db, sql: "drop table orders cascade"})
    says("gone", call(w, "query", %{database: db, sql: "select * from orders"}), "42P01")
    says("from nothing", call(w, "restore_database", %{name: db, from: "nope"}), "nothing was changed")
    same("restore", call(w, "restore_database", %{name: db, from: "before"}), {:ok, %{"restored" => db}})
    same("back", rows(w, db, "select count(*) from orders"), [[2]])
    same("drop", call(w, "drop_database", %{name: "before"}), {:ok, %{"dropped" => "before"}})
    says("drop again", call(w, "drop_database", %{name: "before"}), "does not exist")
    same("list", call(w, "list_databases", %{search: "sho"}), {:ok, %{"columns" => ["name", "port"], "rows" => [[db, nil]], "row_count" => 1}})
  end

  defp reading(r, w) do
    db = ~s(shop "1")
    call(w, "execute", %{database: db, sql: "create sequence s; create function off() returns text language plpgsql as $$ begin perform set_config('transaction_read_only', 'off', false); insert into orders(total) values (100); return 'in'; end $$; create function w() returns int language sql as 'insert into orders(total) values (101) returning id'"})
    names = for t <- ask(r, "tools/list")["result"]["tools"], do: t["name"]
    same("only tools that read", names, ~w(list_databases describe query))
    for tool <- ~w(execute create_database restore_database drop_database), do: ok("#{tool} is off", match?({:refused, -32602, _}, call(r, tool, %{name: "x", database: db, sql: "select 1", from: db})))

    for {to, who} <- [r: r, w: w], sql <- [
          "insert into orders(total) values (3)", "with x as (insert into orders(total) values (3) returning id) select * from x", "select off()", "select w()",
          "select set_config('transaction_read_only', 'off', false), w()", "explain analyze insert into orders(total) values (3)", "select nextval('s')", "create table t(a int)", "create temp table t(a int)",
          "create database sneaky", "drop database postgres", "do $$ begin perform set_config('default_transaction_read_only', 'off', false); commit; insert into orders(total) values (5); end $$",
          "do $$ begin execute 'set transaction read write'; insert into orders(total) values (4); end $$", "select 1; insert into orders(total) values (3)", "commit; insert into orders(total) values (3)",
          "alter role postgres login", "copy orders(note) from stdin", "truncate orders", "vacuum"] do
      ok("#{to} refuses #{sql}", match?({:error, _}, call(who, "query", %{database: db, sql: sql})))
    end

    for sql <- ["commit", "rollback", "set default_transaction_read_only = off", "set transaction read write", "begin", "end"], do: call(r, "query", %{database: db, sql: sql})
    says("and no call helps the next one", call(r, "query", %{database: db, sql: "insert into orders(total) values (3)"}), "25006")
    same("nothing was written", rows(r, db, "select count(*) from orders"), [[2]])
    same("nor made", rows(r, db, "select count(*) from pg_database where datname = 'sneaky'"), [[0]])
    ok("explain", match?({:ok, %{"rows" => [_ | _]}}, call(r, "query", %{database: db, sql: "explain analyze select * from orders"})))
  end

  defp waits(w) do
    from = System.monotonic_time(:millisecond)
    same("a pause", rows(w, "postgres", "select 1 from pg_sleep(0.3)"), [[1]])
    took = System.monotonic_time(:millisecond) - from
    ok("as long as it said", took in 290..900 or took)
    says("a limit", call(w, "execute", %{database: "postgres", sql: "set statement_timeout = 200; select pg_sleep(5)"}), "57014")
  end

  # Several programs with the same directory, and no server.
  defp two(program, dir) do
    call0 = start(program, ["--dir", dir, "--write"])
    call(call0, "execute", %{database: "postgres", sql: "create table n(a int)"})
    stop(call0)
    me = self()
    for i <- 1..4 do
      spawn_link(fn ->
        p = start(program, ["--dir", dir, "--write"])
        got = for j <- 1..25, do: call(p, "execute", %{database: "postgres", sql: "insert into n values ($1)", params: [i * 100 + j]})
        send(me, {:fine, Enum.count(got, &match?({:ok, _}, &1)), Enum.find(got, &(not match?({:ok, _}, &1)))})
        stop(p)
      end)
    end
    for _ <- 1..4, do: (receive do {:fine, n, e} -> ok("four at once", n == 25 or {n, e}) after 60_000 -> ok("four at once", :silent) end)
    p = start(program, ["--dir", dir])
    same("all there", rows(p, "postgres", "select count(distinct a) from n"), [[100]])
    stop(p)
  end

  defp server(program, dir, port, w, r) do
    db = ~s(shop "1")
    s = serve(program, ["--dir", dir, "--port", "#{port}", "--ports", "#{port + 1000}-#{port + 1100}", "--threads", "2"], port)
    {:ok, %{"rows" => [[^db, own]]}} = call(r, "list_databases", %{search: "shop"})
    ok("the server that has the directory is asked", is_integer(own))
    same("and answers", rows(r, db, "select count(*) from orders"), [[2]])
    q = start(program, ["--port", "#{port}", "--write"])
    o = start(program, ["--port", "#{own}"])
    same("by its port", rows(q, db, "select count(*) from orders"), [[2]])
    same("the port of a database", rows(o, db, "select 1"), [[1]])
    says("leads there only", call(o, "query", %{database: "postgres", sql: "select 1"}), "belongs to the database")
    ok("and lists one", match?({:ok, %{"rows" => [[^db, _]]}}, call(o, "list_databases", %{})))
    # Somebody else is connected.
    {:ok, c} = :gen_tcp.connect(~c"127.0.0.1", own, [:binary, active: false])
    hello = <<196_608::32, "user\0me\0database\0x\0\0">>
    :gen_tcp.send(c, [<<byte_size(hello) + 4::32>>, hello])
    {:ok, _} = :gen_tcp.recv(c, 0, 5000)
    {:ok, made} = call(q, "create_database", %{name: "before", from: db})
    ok("a copy of one in use, with a port", is_integer(made["port"]))
    says("in use", call(q, "restore_database", %{name: db, from: "before"}), "`disconnect`")
    same("still there", rows(q, db, "select count(*) from orders"), [[2]])
    ok("no longer", match?({:ok, %{"restored" => ^db, "port" => _}}, call(q, "restore_database", %{name: db, from: "before", disconnect: true})))
    same("the same again", rows(w, db, "select count(*) from orders"), [[2]])
    stop(o)
    halt(s)
    says("nobody there", call(q, "query", %{database: db, sql: "select 1"}), "nothing listens")
    stop(q)
    same("without the server again", rows(r, db, "select count(*) from orders"), [[2]])
    # It starts although one of these uses the directory every moment.
    me = self()
    busy = spawn_link(fn -> p = start(program, ["--dir", dir]); send(me, :on); for(_ <- Stream.cycle([1]), do: call(p, "query", %{database: db, sql: "select 1"})) end)
    receive do :on -> Process.sleep(100) end
    s = serve(program, ["--dir", dir, "--port", "#{port}", "--ports", "none", "--threads", "1"], port)
    ok("a server starts beside one in use", s != nil)
    Process.unlink(busy)
    Process.exit(busy, :kill)
    halt(s)
  end

  defp passwords(program, base, port) do
    [good, bad] = for {n, w} <- [good: "pass,word=1", bad: "other"], do: (f = Path.join(base, "#{n}"); File.write!(f, w <> "\n"); f)
    dir = Path.join(base, "locked")
    s = serve(program, ["--dir", dir, "--port", "#{port}", "--ports", "none", "--password-file", good, "--user", "boss"], port)
    for {how, args} <- [port: ["--port", "#{port}"], dir: ["--dir", dir], files: ["--dir", dir]] do
      if how == :files, do: halt(s)
      a = start(program, args ++ ["--user", "boss", "--password-file", good])
      same("#{how}: in", rows(a, "postgres", "select current_user"), [["boss"]])
      b = start(program, args ++ ["--user", "boss", "--password-file", bad])
      says("#{how}: wrong password", call(b, "query", %{database: "postgres", sql: "select 1"}), "28P01")
      c = start(program, args)
      says("#{how}: none", call(c, "query", %{database: "postgres", sql: "select 1"}), "--password-file")
      Enum.each([a, b, c], &stop/1)
    end
  end

  defp rows(p, db, sql), do: (case call(p, "query", %{database: db, sql: sql}) do {:ok, %{"rows" => r}} -> r; other -> other end)

  defp serve(program, args, port) do
    s = Port.open({:spawn_executable, program}, [:binary, :exit_status, :stderr_to_stdout, args: args])
    {:os_pid, pid} = Port.info(s, :os_pid)
    up = Enum.any?(1..200, fn _ -> case :gen_tcp.connect(~c"127.0.0.1", port, []) do {:ok, c} -> :gen_tcp.close(c); true; _ -> Process.sleep(20); false end end)
    if up, do: {s, pid}
  end

  defp halt({s, pid}) do
    System.cmd("kill", ["#{pid}"])
    receive do {^s, {:exit_status, _}} -> :ok after 5000 -> :ok end
  end
end

Checks.run(System.argv())
