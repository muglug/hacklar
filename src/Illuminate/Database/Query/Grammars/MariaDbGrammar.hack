namespace Illuminate\Database\Query\Grammars;

use type Hacklar\Sql;

/**
 * Laravel's MariaDB query grammar. MariaDB has no optimizer hint for a
 * statement timeout, so a timeout is set with SET STATEMENT
 * max_statement_time, in seconds. It has no LATERAL joins.
 */
final class MariaDbGrammar extends MySqlGrammar {
    <<__Override>>
    protected function compileSelectKeyword(?int $timeout): Sql {
        if ($timeout is null) return Sql::raw('SELECT ');
        return Sql::raw('SET STATEMENT max_statement_time=')
            ->then(Sql::integer($timeout))
            ->then(Sql::raw(' FOR SELECT '));
    }

    // MariaDB has no LATERAL joins.
    <<__Override>>
    public function compileJoinLateral<TParent, TJoined>(
        \Illuminate\Database\Query\JoinLateralClause<TParent, TJoined> $_join,
        Sql $_expression,
    ): Sql {
        throw new \RuntimeException(
            'This database engine does not support lateral joins.',
        );
    }
}
