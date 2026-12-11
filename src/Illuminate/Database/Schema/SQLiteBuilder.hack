namespace Illuminate\Database\Schema;

use namespace HH\Lib\{C, File, Str, Vec};

/**
 * Laravel's SQLite schema builder. The connection keeps no file path, so
 * createDatabase() and dropDatabaseIfExists() take the path, and
 * dropAllTables() drops each table with foreign keys off rather than
 * truncating the database file or editing sqlite_master.
 */
final class SQLiteBuilder extends Builder {
    /* HAKANA_IGNORE[UnusedReturnValue] Laravel API. */
    <<__Override>>
    public async function createDatabase(string $name): Awaitable<bool> {
        // Laravel's File::put() result: false when the file cannot be written.
        try {
            $file = File\open_write_only($name, File\WriteMode::TRUNCATE);
            $file->close();
        } catch (\HH\Lib\OS\ErrnoException $_) {
            return false;
        }
        return true;
    }

    /* HAKANA_IGNORE[UnusedInheritedMethod] Laravel API. */
    <<__Override>>
    public async function dropDatabaseIfExists(string $name): Awaitable<bool> {
        // Laravel's File::delete() result: false when the path cannot be
        // removed.
        return !\file_exists($name) || (!\is_dir($name) && \unlink($name));
    }

    <<__Override>>
    public async function getTables(
        ?string $schema = null,
    ): Awaitable<vec<SchemaTable>> {
        $grammar = $this->grammar as Grammars\SQLiteGrammar;
        try {
            $withSize = await $this->connection
                ->scalar($grammar->compileDbstatExists());
        } catch (\Exception $_) {
            $withSize = false;
        }
        $withSize = $withSize is nonnull &&
            $withSize !== false &&
            (int)\Hacklar\Value::number($withSize) !== 0;
        // SQLite before 3.37 has no pragma_table_list: each schema's
        // sqlite_master is read instead, as Laravel does.
        if (
            \version_compare(
                await $this->connection->getServerVersion(),
                '3.37.0',
                '<',
            )
        ) {
            $schemas = vec[$schema ?? ''];
            if ($schema is null) {
                $listings = await $this->getSchemas();
                $schemas = Vec\map($listings, $listing ==> $listing['name']);
            }
            $tables = vec[];
            foreach ($schemas as $name) {
                $tables = Vec\concat(
                    $tables,
                    await $this->connection->selectFromWriteConnection(
                        $grammar->compileLegacyTables($name, $withSize),
                    ),
                );
            }
            return
                $this->connection->getPostProcessor()->processTables($tables);
        }
        return $this->connection->getPostProcessor()->processTables(
            await $this->connection->selectFromWriteConnection(
                $grammar->compileTables($schema, $withSize),
            ),
        );
    }

    <<__Override>>
    public async function getViews(
        ?string $schema = null,
    ): Awaitable<vec<SchemaView>> {
        $schemas = vec[$schema ?? ''];
        if ($schema is null)
            $schemas = Vec\map(await $this->getSchemas(), $s ==> $s['name']);
        $views = vec[];
        foreach ($schemas as $name) {
            foreach (
                await $this->connection->selectFromWriteConnection(
                    $this->grammar->compileViews($name),
                ) as $row
            )
                $views[] = $row;
        }
        return $this->connection->getPostProcessor()->processViews($views);
    }

    <<__Override>>
    public async function getColumns(
        string $table,
    ): Awaitable<vec<SchemaColumn>> {
        list($schema, $table) = $this->parseSchemaAndTable($table);
        $table = $this->grammar->getTablePrefix().$table;
        $grammar = $this->grammar as Grammars\SQLiteGrammar;
        $sql = await $this->connection
            ->scalar($grammar->compileSqlCreateStatement($schema, $table));
        return $this->connection->getPostProcessor()->processColumns(
            await $this->connection->selectFromWriteConnection(
                $grammar->compileColumns($schema, $table),
            ),
            $sql is string ? $sql : '',
        );
    }

    <<__Override>>
    public async function dropAllTables(): Awaitable<void> {
        $tables = await $this->getTableListing(null, false);
        if (C\is_empty($tables)) return;
        await $this->withoutForeignKeyConstraints(async () ==> {
            foreach ($tables as $table)
                await $this->connection->statement(
                    \Hacklar\Sql::raw('drop table if exists ')
                        ->then($this->grammar->wrapTable($table, '')),
                );
        });
    }

    <<__Override>>
    public async function dropAllViews(): Awaitable<void> {
        foreach (await $this->getViews('main') as $view)
            await $this->connection->statement(
                \Hacklar\Sql::raw('drop view if exists ')
                    ->then($this->grammar->wrapTable($view['name'], '')),
            );
    }

    // A pragma's value, or sets it when a value is given.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public async function pragma(
        string $key,
        ?arraykey $value = null,
    ): Awaitable<mixed> {
        $grammar = $this->grammar as Grammars\SQLiteGrammar;
        if ($value is null) {
            // HHVM's PDO returns pragma integers as strings, where PHP's
            // returns ints.
            $read = await $this->connection->scalar($grammar->pragma($key));
            return $read is string && \ctype_digit($read) ? (int)$read : $read;
        }
        return await $this->connection
            ->statement($grammar->pragma($key, $value));
    }

    // Empties the database file at the path.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public async function refreshDatabaseFile(
        ?string $path = null,
    ): Awaitable<void> {
        await $this->createDatabase(
            $path ?? $this->connection->getDatabaseName(),
        );
    }

    <<__Override>>
    public async function getCurrentSchemaListing(): Awaitable<vec<string>> {
        return vec['main'];
    }
}
