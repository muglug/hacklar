# Getting started

## Requirements

Hacklar needs HHVM with the async MySQL and PDO SQLite extensions. Model generation uses Python 3 and [Hakana](https://github.com/slackhq/hakana). Browser assets need Node 22.12 or later.

## Run the example

Run these commands from the repository root with the HHVM binary on your PATH.

```sh
make migrate
make serve
```

```sh
curl -i -H 'Content-Type: application/json' -d \
  '{"id":1,"name":"Ada","email":"ada@example.org"}' http://127.0.0.1:8080/users
curl http://127.0.0.1:8080/users/1
```

Both targets compile the Hack sources into `build/hhvm.hhbc` and run HHVM in repo-authoritative mode. Use `make hhbc` to build the bytecode on its own.

## Choosing a database

The default database is `example/app.sqlite`. Set `DB_DATABASE` to choose another file. For MySQL, set `DB_CONNECTION=mysql`, `DB_HOST`, `DB_PORT`, `DB_DATABASE`, `DB_USERNAME`, and `DB_PASSWORD` before running migrations and starting the server. The MySQL database must already exist.

## Environment files

The example's HTTP and CLI entry points load `.env` from the project root. Copy `.env.example` for a local installation. Variables already set by the server or command shell take precedence, including empty values. Use single quotes for literals and double quotes for escapes and `${NAME}` expansion. File values are available to child processes. Read settings with `Environment::get`, `Environment::integer`, and `Environment::flag`.

## Next steps

Read [Application setup](application.md) to configure services and providers, [Routing](routing.md) to add endpoints, and [Typed queries](queries.md) to read and write data.

[Back to the documentation index](README.md)
