namespace Illuminate\Testing\Constraints;

use type HackCompat\Testing\{Constraint, DatabaseRows};
use type Illuminate\Database\Connection;

/**
 * Laravel's HasInDatabase constraint. Queries await here, so load() runs
 * them for the table before the constraint is evaluated; Laravel queries
 * in matches().
 */
final class HasInDatabase extends Constraint {
    protected int $show = 3;
    private bool $found = false;
    private string $additionalInfo = '';

    public function __construct(
        protected Connection $database,
        protected dict<string, \HackCompat\Scalar> $data,
    ) {}

    // Run the table's queries for matches() and the failure description.
    public async function load(string $table): Awaitable<this> {
        $this->found = await DatabaseRows::exists($this->database, $table, $this->data);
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
        return 'a row in the table ['.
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
