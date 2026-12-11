namespace Illuminate\Database\Migrations;

/**
 * Laravel's Migration base class. Laravel's migrator requires each
 * migration file and calls up() and down(); this project's migrator runs
 * \HackCompat\Migration manifest records, so a Migration subclass returns
 * its statements for a dialect and toRecord() wraps it as the record the
 * migrator runs. shouldRun() becomes the record's should_run.
 * $withinTransaction is kept for Laravel's API: the migrator decides the
 * transaction for the whole run.
 */
/* HAKANA_IGNORE[UnusedClass] Laravel API. */
abstract class Migration {
    protected ?string $connection = null;
    public bool $withinTransaction = true;

    // The statements that apply the migration.
    abstract public function up(\Hacklar\Dialect $dialect): vec<\Hacklar\Sql>;

    // The statements that reverse it; none by default.
    public function down(\Hacklar\Dialect $_dialect): vec<\Hacklar\Sql> {
        return vec[];
    }

    public function getConnection(): ?string {
        return $this->connection;
    }

    public function shouldRun(): bool {
        return true;
    }

    // The manifest record for this migration under $id.
    private function toRecord(
        string $id,
        \Hacklar\Dialect $dialect,
    ): \HackCompat\Migration {
        return shape(
            'id' => $id,
            'statements' => $this->up($dialect),
            'down' => $this->down($dialect),
            'should_run' => () ==> $this->shouldRun(),
        );
    }
}
