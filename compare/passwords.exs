# Logs in with passwords through psql on microcyte and on a real Postgres that asks for them, and prints where the answers
# differ. Both have the superuser `admin` with the password `admin-pw`.
# It DROPS the users ann, bob, cat and dan and the databases ann_db and bob_db on both.
#
#   elixir compare/passwords.exs MICROCYTE_PORT POSTGRES_PORT
defmodule Passwords do
  @admin {"admin", "admin-pw", "postgres"}
  # The verifier of the password `made before`, as `\password` sends it.
  defp made_before do
    salt = "0123456789abcdef"
    salted = :crypto.pbkdf2_hmac(:sha256, "made before", salt, 5000, 32)
    key = fn name -> :crypto.mac(:hmac, :sha256, salted, name) end
    "SCRAM-SHA-256$5000:#{Base.encode64(salt)}$#{Base.encode64(:crypto.hash(:sha256, key.("Client Key")))}:#{Base.encode64(key.("Server Key"))}"
  end

  defp steps do
    who = "select current_user, session_user, current_setting('is_superuser')"
    [
      {@admin, "drop database if exists ann_db"}, {@admin, "drop database if exists bob_db"}, {@admin, "drop user if exists ann, bob, cat, dan"},
      {@admin, who}, {{"admin", "wrong", "postgres"}, who}, {{"admin", "", "postgres"}, who}, {{"nobody", "x", "postgres"}, who},
      {@admin, "create user ann password 'secret'"}, {@admin, "create user ann password 'other'"}, {@admin, "create role bob with login encrypted password '#{made_before()}'"},
      {@admin, "create role cat"}, {@admin, "create user dan"}, {@admin, "create user public"}, {@admin, "create user pg_x"},
      {@admin, "create user eve superuser nosuperuser"}, {@admin, "create user eve password"}, {@admin, "create user eve nonsense"}, {@admin, "alter user eve password 'x'"},
      {@admin, "drop user eve"}, {@admin, "drop user if exists eve"},
      {@admin, "create database ann_db owner ann"}, {@admin, "create database bob_db"}, {@admin, "alter database bob_db owner to bob"},
      {@admin, "create database x_db owner eve"}, {@admin, "alter database bob_db owner to eve"}, {@admin, "alter database no_db owner to ann"},
      {{"ann", "secret", "ann_db"}, who}, {{"ann", "Secret", "ann_db"}, who}, {{"bob", "made before", "bob_db"}, who},
      {{"cat", "x", "postgres"}, who}, {{"dan", "x", "postgres"}, who},
      {@admin, "alter user cat password 'purr'"}, {{"cat", "purr", "postgres"}, who},
      {{"ann", "secret", "ann_db"}, "create table t(id serial primary key, s text); insert into t(s) values ('hers'); select * from t"},
      {{"admin", "admin-pw", "ann_db"}, "select * from t"},
      {{"ann", "secret", "ann_db"}, "create user eve"}, {{"ann", "secret", "ann_db"}, "alter user bob password 'x'"}, {{"ann", "secret", "ann_db"}, "alter user ann superuser"},
      {{"ann", "secret", "ann_db"}, "drop user bob"}, {{"ann", "secret", "ann_db"}, "create database more"}, {{"ann", "secret", "ann_db"}, "drop database bob_db"},
      {{"ann", "secret", "ann_db"}, "alter user ann password 'changed'"}, {{"ann", "secret", "ann_db"}, "select 1"}, {{"ann", "changed", "ann_db"}, "select 1"},
      {{"ann", "changed", "ann_db"}, "alter user current_user password 'secret'"}, {{"ann", "secret", "ann_db"}, "select 2"},
      {@admin, "alter user ann createdb"}, {{"ann", "secret", "ann_db"}, "drop database if exists ann_more"}, {{"ann", "secret", "ann_db"}, "create database ann_more"},
      {{"ann", "secret", "ann_db"}, "create database for_bob owner bob"}, {{"ann", "secret", "ann_db"}, "create database stolen template bob_db"},
      {{"ann", "secret", "ann_more"}, who}, {{"ann", "secret", "ann_db"}, "drop database ann_more"},
      {@admin, "select datname, pg_get_userbyid(datdba) from pg_database where datname like '%\\_db' order by 1"},
      {@admin, "select rolname, rolsuper, rolcreatedb, rolcanlogin, rolpassword from pg_roles where rolname in ('admin', 'ann', 'bob', 'cat', 'dan') order by 1"},
      {@admin, "select usename, usesuper from pg_user where usename in ('admin', 'ann', 'bob', 'cat', 'dan') order by 1"},
      {@admin, "\\du ann"}, {{"ann", "secret", "ann_db"}, "\\dt"},
      {@admin, "drop user ann"}, {@admin, "drop user admin"}, {@admin, "alter user bob nologin"}, {{"bob", "made before", "bob_db"}, who},
      {@admin, "alter user bob login password null"}, {{"bob", "made before", "bob_db"}, who},
      {@admin, "alter user cat password ''"}, {{"cat", "", "postgres"}, who},
      {@admin, "drop database ann_db"}, {@admin, "drop database bob_db"}, {@admin, "drop role ann, bob, cat, dan"}, {{"ann", "secret", "postgres"}, who},
      # What differs on purpose.
      {@admin, "create user ann password 'secret'"}, {{"ann", "secret", "postgres"}, who}, {{"ann", "secret", "no_db"}, who},
      {@admin, "begin; create user bob; rollback"}, {@admin, "create user bob password 'pässword'"}, {@admin, "create user bob password 'md5#{String.duplicate("a", 32)}'"},
      {@admin, "create user bob valid until '2030-01-01'"}, {@admin, "alter user admin nosuperuser"}, {@admin, "drop user if exists ann, bob"}
    ]
  end

  def run([mine, real]) do
    results = for {{user, password, database}, sql} <- steps() do
      [a, b] = for port <- [real, mine] do
        {out, code} = System.cmd("psql", ["-X", "-h", "127.0.0.1", "-p", port, "-U", user, "-w", "-v", "VERBOSITY=verbose", "-c", sql, database], env: [{"PGPASSWORD", password}, {"PGCONNECT_TIMEOUT", "5"}], stderr_to_stdout: true)
        {out |> String.replace(~r/^LOCATION:.*\n/m, "") |> String.replace(port, "PORT"), code}
      end
      {"#{user} in #{database}: #{sql}", a, b}
    end
    different = Enum.reject(results, fn {_, a, b} -> a == b end)
    IO.puts("#{length(results)} steps, #{length(different)} differ")
    for {what, {a, _}, {b, _}} <- different, do: IO.puts("\n#{what}\n  postgres #{a}  microcyte  #{b}")
  end
end

Passwords.run(System.argv())
