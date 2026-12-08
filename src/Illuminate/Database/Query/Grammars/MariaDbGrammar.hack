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

    /* HAKANA_IGNORE[UnusedInheritedMethod] Laravel API. */
    <<__Override>>
    public function compileJsonValueCast(Sql $value): Sql {
        return Sql::raw('json_query(')->then($value)
            ->then(Sql::raw(', '))
            ->then(Sql::literal('$'))
            ->then(Sql::raw(')'));
    }

    <<__Override>>
    public function compileThreadCount(): ?Sql {
        // The async MySQL client rejects quoted literals in raw SQL, so the
        // variable name is bound.
        return Sql::raw('SELECT variable_value AS ')
            ->then(Sql::identifier('Value'))
            ->then(
                Sql::raw(
                    ' FROM information_schema.global_status WHERE variable_name = ',
                ),
            )
            ->then(Sql::value('THREADS_CONNECTED'));
    }

    <<__Override>>
    public function compileVectorDistanceExpression(
        Sql $column,
        Sql $vector,
    ): Sql {
        return Sql::raw('vec_distance_cosine(')
            ->then($column)
            ->then(Sql::raw(', vec_fromtext('))
            ->then($vector)
            ->then(Sql::raw('))'));
    }

    <<__Override>>
    public function supportsVectorDistance(): bool {
        return true;
    }

    /* HAKANA_IGNORE[UnusedInheritedMethod] Laravel API. */
    <<__Override>>
    public function useLegacyGroupLimit(
        string $_serverVersion,
        bool $_isMaria = true,
    ): bool {
        return false;
    }

    <<__Override>>
    protected function wrapJsonSelector(string $value): Sql {
        list($field, $path) = $this->wrapJsonFieldAndPath($value);
        return Sql::raw('json_value(')
            ->then($field)
            ->then(Sql::raw(', '))
            ->then($path)
            ->then(Sql::raw(')'));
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
