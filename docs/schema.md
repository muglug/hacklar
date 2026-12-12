# Schema, migrations and seeding

## Schema snapshots and model generation

Put one CREATE TABLE snapshot in each `database/schema/<table>.sql` file. A same-named JSON sidecar accepts `class_name`, `update_skip_fields`, `skip_insert`, `skip_update`, `column_sets`, `belongs_to`, `has_one`, `has_many`, and `belongs_to_many`. The generator reads column order, defaults, nullability, auto-increment markers, and single or compound primary keys. It accepts common SQLite and MySQL declarations, including backticked identifiers and MySQL index annotations. It handles a defined DDL subset and rejects unknown column types. Each table has a directory under `generated/` containing its model, query, field enum, and a `types.hack` for its row and write shapes. The generator formats these files with `hakana format`.

```sh
bin/models
bin/models --table users
bin/models --check
```

`bin/models` also generates `generated/Tables.hack` for [DB::table()](queries.md). Even `--table users` refreshes the labels for the whole schema. The registry is ignored by Git. Run `make tables` before opening a fresh checkout in an editor. The build and check targets generate it automatically.

Applications that generate models separately can run `bin/models --tables-only --source database/schema --output generated` without Hakana. Include the resulting file in the Hack build. Use `--no-tables` for additional fixture schemas in the same build so there is only one table enum.

Row fields are required, including nullable fields. Generated insert fields become optional for nullable, defaulted, and explicitly auto-incrementing columns. SQLite's implicit rowid inference is outside the generator's DDL subset. Integer columns map to Hack `int`, approximate numerics to `float`, and text, binary, date, JSON and decimal columns to `string`. For exact decimals in SQLite, use TEXT storage to preserve precision. The HHBC build automatically includes new models.

## Migrations

Keep migration history in `App\migrations()` and update the model snapshots when the schema changes. Migration IDs are recorded once. SQLite migrations acquire a write transaction. MySQL migrations acquire a database-specific advisory lock. MySQL implicitly commits DDL, so write restartable migration statements such as `CREATE TABLE IF NOT EXISTS`.

Run `bin/migration create_widgets` to create a timestamped Hack migration in `example/migrations`. Fill its statement vector with literal `Sql::raw` statements before running `make migrate`. The scaffold receives the SQL dialect for engine-specific statements. Its generated manifest registers each file in order at compile time. After merging migration files from another branch, run `bin/migration --refresh`. `bin/migration --check` detects a stale manifest. The CLI's `migrate:status` prints pending and applied IDs once `migrate:install` or a first `migrate` has created the migrations table; before that it reports "Migration table not found.", as Laravel does.

## Seeding

After migrating, run `db:seed` for all registered seeders, or `db:seed users` for the example people. The example reserves IDs 10001 through 10005 and skips existing IDs. Seeders share a transaction. The seeder uses `Models\Users::factory()` (the `App\UsersFactory` class, named by the `factory` option in `database/schema/users.json`): `on($transaction)` picks the connection, `sequence()` and `state()` supply attributes, `make()` builds unsaved models and `create()` saves them.

[Back to the documentation index](README.md)
