namespace Illuminate\Database\Concerns;

// Laravel's ExplainsQueries. Laravel returns the plan rows as a
// Collection; the rows are returned here. The grammar writes the EXPLAIN
// form for the engine (SQLite's EXPLAIN QUERY PLAN).
trait ExplainsQueries {
    abstract public function getGrammar(
    ): \Illuminate\Database\Query\Grammars\Grammar;
    abstract public function toSql(): \Hacklar\Sql;
    abstract protected function read(
        \Hacklar\Sql $sql,
    ): Awaitable<\HackCompat\QueryResult>;

    // The engine's plan for this query.
    public async function explain(): Awaitable<vec<\HackCompat\RawRow>> {
        $result = await $this->read(
            $this->getGrammar()->compileExplain($this->toSql()),
        );
        return $result['rows'];
    }
}
