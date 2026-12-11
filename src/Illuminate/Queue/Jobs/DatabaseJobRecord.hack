namespace Illuminate\Queue\Jobs;

type DatabaseJobRow = shape(
    'id' => string,
    'queue' => string,
    'payload' => string,
    'attempts' => int,
    'reserved_at' => ?int,
    'available_at' => ?int,
    'created_at' => ?int,
);

/**
 * A database job row. Laravel reads columns through __get; here the
 * row's columns are a typed shape, read through record().
 */
final class DatabaseJobRecord {
    use \Illuminate\Support\InteractsWithTime;

    public function __construct(protected DatabaseJobRow $record) {}

    // Increment the number of times the job has been attempted.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function increment(): int {
        $this->record['attempts']++;
        return $this->record['attempts'];
    }

    // Update the "reserved at" timestamp of the job.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function touch(): int {
        $reservedAt = $this->currentTime();
        $this->record['reserved_at'] = $reservedAt;
        return $reservedAt;
    }

    // The row's columns.
    private function record(): DatabaseJobRow {
        return $this->record;
    }
}
