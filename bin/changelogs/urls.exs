IO.puts("changelog script started")

Mix.Dep.Lock.read()
|> Enum.sort_by(fn {app, _lock} -> to_string(app) end)
|> Enum.each(fn {app, lock} ->
  package = to_string(app)

  # Hex lock entries look like {:hex, :package, "version", ...}

  version =
    if is_tuple(lock) and tuple_size(lock) >= 3 and elem(lock, 0) == :hex do
      elem(lock, 2)
    else
      nil
    end

  if version do
    IO.puts("#{package} #{version}\thttps://hex.pm/packages/#{package}/#{version}/changelog")
  else
    IO.puts("#{package}\t(no Hex version found in lock entry)")
  end
end)
