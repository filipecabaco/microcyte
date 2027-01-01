# Workers take jobs from one table with FOR UPDATE SKIP LOCKED, and some of them give up half way.
# Every job has to be done once, and no worker may wait for the job of another.
# It DROPS the table `jobs` in the database `postgres`.
#
#   elixir compare/queue.exs PORT USER [WORKERS] [JOBS]
Mix.install([{:postgrex, "~> 0.22"}])

defmodule Queue do
  @take "select id from jobs where not done order by id limit 1 for update skip locked"

  def run([port, user | more]) do
    [workers, jobs] = Enum.map(more, &String.to_integer/1) ++ Enum.drop([16, 2000], length(more))
    opts = [hostname: "127.0.0.1", port: String.to_integer(port), username: user, database: "postgres", pool_size: 1]
    {:ok, c} = Postgrex.start_link(opts)
    Postgrex.query!(c, "drop table if exists jobs", [])
    Postgrex.query!(c, "create table jobs (id int primary key, done bool not null default false, times int not null default 0)", [])
    Postgrex.query!(c, "insert into jobs (id) select generate_series(1, $1::int)", [jobs])
    from = System.monotonic_time(:millisecond)
    counts = 1..workers |> Enum.map(fn n -> Task.async(fn -> {:ok, w} = Postgrex.start_link(opts); work(w, n, 0) end) end) |> Task.await_many(120_000)
    took = System.monotonic_time(:millisecond) - from
    %{rows: [[done, most, least]]} = Postgrex.query!(c, "select count(*) filter (where done), max(times), min(times) from jobs", [])
    kept = held_apart(c, opts)
    Postgrex.query!(c, "drop table jobs", [])
    good = done == jobs and most == 1 and least == 1 and Enum.sum(counts) == jobs and kept
    IO.puts("#{done} of #{jobs} jobs done by #{workers} workers in #{took} ms, each #{least} to #{most} times: #{if good, do: "all as it should be", else: "WRONG"}")
    unless good, do: System.halt(1)
  end

  # Every seventh job is taken and given back once in a while.
  defp work(w, n, did) do
    got = Postgrex.transaction(w, fn t ->
      case Postgrex.query!(t, @take, []).rows do
        [] -> :empty
        [[id]] when rem(id + n + did, 7) == 0 and did > 0 -> Postgrex.rollback(t, :gave_up)
        [[id]] -> Postgrex.query!(t, "update jobs set done = true, times = times + 1 where id = $1", [id]); :did
      end
    end)
    case got do
      {:ok, :did} -> work(w, n, did + 1)
      {:error, :gave_up} -> work(w, n + 1, did)
      # Others may still give theirs back.
      {:ok, :empty} -> if Postgrex.query!(w, "select count(*) from jobs where not done", []).rows == [[0]], do: did, else: work(w, n, did)
    end
  end

  # With a job in the hands of each of a few, the next one still gets its own at once.
  defp held_apart(c, opts) do
    Postgrex.query!(c, "update jobs set done = false where id <= 5", [])
    me = self()
    all = for _ <- 1..5 do
      Task.async(fn ->
        {:ok, w} = Postgrex.start_link(opts)
        Postgrex.transaction(w, fn t -> [[id]] = Postgrex.query!(t, @take, []).rows; send(me, {:has, id}); receive do :go -> id end end)
      end)
    end
    ids = for _ <- all, do: (receive do {:has, id} -> id after 5000 -> nil end)
    for t <- all, do: send(t.pid, :go)
    Task.await_many(all)
    Enum.sort(ids) == [1, 2, 3, 4, 5]
  end
end

Queue.run(System.argv())
