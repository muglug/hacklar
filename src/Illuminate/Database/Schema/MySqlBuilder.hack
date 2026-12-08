namespace Illuminate\Database\Schema;

use namespace HH\Lib\{C, Vec};

<<__Sealed(MariaDbBuilder::class)>>
class MySqlBuilder extends Builder {
    <<__Override>>
    public async function dropAllTables(): Awaitable<void> {
        $tables =
            await $this->getTableListing(await $this->getCurrentSchemaName());
        if (C\is_empty($tables)) return;
        $grammar = $this->grammar as Grammars\MySqlGrammar;
        await $this->withoutForeignKeyConstraints(
            () ==> $this->connection
                ->statement($grammar->compileDropAllTables($tables)),
        );
    }

    <<__Override>>
    public async function dropAllViews(): Awaitable<void> {
        $views = Vec\map(
            await $this->getViews(await $this->getCurrentSchemaName()),
            $view ==> $view['schema_qualified_name'],
        );
        if (C\is_empty($views)) return;
        $grammar = $this->grammar as Grammars\MySqlGrammar;
        await $this->connection
            ->statement($grammar->compileDropAllViews($views));
    }

    // The connection's database, which Laravel reads from its config.
    <<__Override>>
    public async function getCurrentSchemaListing(): Awaitable<?vec<string>> {
        $name = await $this->connection
            ->scalar(\Hacklar\Sql::raw('select database()'));
        return $name is string ? vec[$name] : null;
    }
}
