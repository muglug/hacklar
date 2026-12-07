namespace Hacklar;

use type HackCompat\{RawRow};

type FailedJobData = shape(
    'id' => string,
    'name' => string,
    'attempts' => int,
    'payload' => ?string,
    'failed_at' => ?int,
);

final class FailedJob {
    public function __construct(
        public string $id,
        public string $connection,
        public string $queue,
        public string $name,
        public int $attempts,
        public ?string $payload,
        public ?int $failedAt,
    ) {}

    public static function data(RawRow $row): FailedJobData {
        $failedAt = $row['failed_at'] ?? null;
        return shape(
            'id' => ($row['id'] ?? null) as string,
            'name' => ($row['name'] ?? null) as string,
            'attempts' => Value::integer($row['attempts'] ?? null),
            'payload' => ($row['payload'] ?? null) as ?string,
            'failed_at' => $failedAt is null ? null : Value::integer($failedAt),
        );
    }
}
