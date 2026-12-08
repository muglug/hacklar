namespace Illuminate\Testing\Constraints;

use type HackCompat\Testing\{Constraint, DatabaseRows};
use type Illuminate\Database\Connection;

/**
 * Laravel's CountInDatabase constraint. load() counts the table's rows
 * before the constraint is evaluated, as queries await here.
 */
final class CountInDatabase extends Constraint {
    protected int $actualCount = 0;

    public function __construct(
        protected Connection $database,
        protected int $expectedCount,
    ) {}

    public async function load(string $table): Awaitable<this> {
        $this->actualCount = await DatabaseRows::count($this->database, $table);
        return $this;
    }

    <<__Override>>
    public function matches(mixed $_table): bool {
        return $this->actualCount === $this->expectedCount;
    }

    <<__Override>>
    public function failureDescription(mixed $table): string {
        return 'table ['.
            (string)($table as arraykey).
            '] matches expected entries count of '.
            (string)$this->expectedCount.
            '. Entries found: '.
            (string)$this->actualCount.
            ".\n";
    }

    <<__Override>>
    public function toString(): string {
        return nameof self;
    }
}
