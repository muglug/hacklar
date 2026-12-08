namespace Illuminate\Database\Query\Grammars;

use namespace HH\Lib\{C, Str};
use type HackCompat\Database\DatePart;
use type Illuminate\Database\Query\IndexHint;
use type Hacklar\Sql;

/**
 * Laravel's SQLite query grammar. SQLite has only INDEXED BY, for one
 * forced index, and ignores the other hints, as Laravel's does; it has no
 * locks or timeouts. BEGIN takes the connection's transaction_mode.
 */
final class SQLiteGrammar extends Grammar {
    public function __construct(private ?string $transactionMode = null) {}

    <<__Override>>
    public function dialect(): \Hacklar\Dialect {
        return \Hacklar\Dialect::SQLITE;
    }

    <<__Override>>
    public function compileIndexHint(?IndexHint $indexHint): Sql {
        if ($indexHint is null) return Sql::raw('');
        $indexes = self::hintedIndexes($indexHint);
        if (
            !self::isForced($indexHint) ||
            C\count($indexes) > 1 ||
            Str\lowercase($indexes[0]) === 'primary'
        ) return Sql::raw('');
        return Sql::raw(' INDEXED BY ')->then(Sql::identifier($indexes[0]));
    }

    <<__Override>>
    protected function compileNoLimit(): Sql {
        return Sql::raw(' LIMIT -1');
    }

    <<__Override>>
    public function compileDatePart(DatePart $part, Sql $column): Sql {
        switch ($part) {
            case DatePart::Date:
                $format = Sql::raw("strftime('%%Y-%%m-%%d', ");
                break;
            case DatePart::Time:
                $format = Sql::raw("strftime('%%H:%%M:%%S', ");
                break;
            case DatePart::Day:
                $format = Sql::raw("strftime('%%d', ");
                break;
            case DatePart::Month:
                $format = Sql::raw("strftime('%%m', ");
                break;
            case DatePart::Year:
                $format = Sql::raw("strftime('%%Y', ");
                break;
        }
        return $format->then($column)->then(Sql::raw(')'));
    }

    <<__Override>>
    public function compileExplain(Sql $query): Sql {
        return Sql::raw('EXPLAIN QUERY PLAN ')->then($query);
    }

    <<__Override>>
    public function compileBeginTransaction(): Sql {
        switch (Str\uppercase($this->transactionMode ?? '')) {
            case 'DEFERRED':
                return Sql::raw('BEGIN DEFERRED TRANSACTION');
            case 'IMMEDIATE':
                return Sql::raw('BEGIN IMMEDIATE TRANSACTION');
            case 'EXCLUSIVE':
                return Sql::raw('BEGIN EXCLUSIVE TRANSACTION');
            default:
                return Sql::raw('BEGIN');
        }
    }
}
