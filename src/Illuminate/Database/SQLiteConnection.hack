namespace Illuminate\Database;

use namespace HH\Lib\{C, Regex, Str, Vec};

// Laravel's SQLiteConnection. BEGIN takes the configured transaction_mode
// (DEFERRED, IMMEDIATE or EXCLUSIVE), as Laravel's does on PHP 8.4.
final class SQLiteConnection extends Connection {
    <<__Override>>
    public function getDriverTitle(): string {
        return 'SQLite';
    }

    <<__Override>>
    protected function isUniqueConstraintError(\Exception $exception): bool {
        return parent::isUniqueConstraintError($exception) ||
            Regex\matches(
                $exception->getMessage(),
                re'#(column(s)? .* (is|are) not unique|UNIQUE constraint failed: .*)#i',
            );
    }

    <<__Override>>
    protected function parseUniqueConstraintViolation(
        \Exception $exception,
    ): shape('columns' => vec<string>, 'index' => ?string) {
        $matches = Regex\first_match(
            $exception->getMessage(),
            re'#UNIQUE constraint failed: (.+)#i',
        );
        $columns = vec[];
        if ($matches is nonnull)
            $columns = Vec\map(
                Str\split($matches[1], ','),
                $column ==> C\lastx(Str\split(Str\trim($column), '.')),
            );
        return shape('columns' => $columns, 'index' => null);
    }

    <<__Override>>
    protected function getDefaultQueryGrammar(): Query\Grammars\Grammar {
        $mode = $this->getConfig('transaction_mode');
        return (
            new Query\Grammars\SQLiteGrammar(
                $mode is string ? $mode : null,
                $this,
            )
        )->setTablePrefix($this->tablePrefix);
    }

    <<__Override>>
    public function getSchemaBuilder(): Schema\Builder {
        return new Schema\SQLiteBuilder($this);
    }

    <<__Override>>
    protected function getDefaultSchemaGrammar(): Schema\Grammars\Grammar {
        return new Schema\Grammars\SQLiteGrammar(shape(
            'prefix' => $this->tablePrefix,
        ));
    }

    <<__Override>>
    public function getSchemaState(): Schema\SchemaState {
        return new Schema\SqliteSchemaState($this);
    }

    <<__Override>>
    protected function getDefaultPostProcessor(): Query\Processors\Processor {
        return new Query\Processors\SQLiteProcessor();
    }
}
