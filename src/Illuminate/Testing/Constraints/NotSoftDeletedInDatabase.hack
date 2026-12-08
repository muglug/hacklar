namespace Illuminate\Testing\Constraints;

use type HackCompat\Testing\{Constraint, DatabaseRows};
use type Illuminate\Database\Connection;

/**
 * Laravel's NotSoftDeletedInDatabase constraint. load() runs the table's queries before the
 * constraint is evaluated, as queries await here.
 */
final class NotSoftDeletedInDatabase extends Constraint {
    protected int $show = 3;
    private bool $found = false;
    private string $additionalInfo = '';

    public function __construct(
        protected Connection $database,
        protected dict<string, \HackCompat\Scalar> $data,
        protected string $deletedAtColumn,
    ) {}

    public async function load(string $table): Awaitable<this> {
        $this->found = await DatabaseRows::exists(
            $this->database,
            $table,
            $this->data,
            vec[\Hacklar\Sql::compare(
                $this->deletedAtColumn,
                \Hacklar\Comparison::EQ,
                null,
            )],
        );
        $this->additionalInfo = $this->found
            ? ''
            : await DatabaseRows::additionalInfo(
                $this->database,
                $table,
                $this->data,
                $this->show,
            );
        return $this;
    }

    <<__Override>>
    public function matches(mixed $_table): bool {
        return $this->found;
    }

    <<__Override>>
    public function failureDescription(mixed $table): string {
        return 'any existing row in the table ['.
            (string)($table as arraykey).
            '] matches the attributes '.
            $this->toString().
            ".\n\n".
            $this->additionalInfo;
    }

    <<__Override>>
    public function toString(): string {
        return DatabaseRows::encode($this->data);
    }
}
