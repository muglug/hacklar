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
        public ?string $exception = null,
    ) {}

    // A failure as Laravel's database and file providers log it: the job's
    // name and attempts come from its payload's displayName and attempts.
    public static function logged(
        string $id,
        string $connection,
        string $queue,
        string $payload,
        string $exception,
        int $failedAt,
    ): FailedJob {
        $name = self::payloadValue($payload, 'displayName');
        $attempts = self::payloadValue($payload, 'attempts');
        return new FailedJob(
            $id,
            $connection,
            $queue,
            $name is string ? $name : '',
            $attempts is int ? $attempts : 0,
            $payload,
            $failedAt,
            $exception,
        );
    }

    // A top-level value of a JSON job payload, or null.
    public static function payloadValue(string $payload, string $key): mixed {
        $decoded = self::decode($payload);
        return $decoded is dict<_, _> ? $decoded[$key] ?? null : null;
    }

    // Decoded JSON, typed mixed so callers refine it.
    public static function decode(string $json): mixed {
        return \json_decode($json, true, 512, \JSON_FB_HACK_ARRAYS);
    }

    // failed_at as Laravel's providers store it: UTC "Y-m-d H:i:s".
    public static function formatFailedAt(\DateTimeInterface $time): string {
        return (new \DateTimeImmutable('@'.(string)$time->getTimestamp()))
            ->format('Y-m-d H:i:s') as string;
    }

    // The logged exception: its string form converted to UTF-8, replacing
    // invalid sequences, as Laravel's mb_convert_encoding call does.
    public static function describe(\Throwable $exception): string {
        return (string)\mb_convert_encoding($exception->__toString(), 'UTF-8');
    }

    // A row of a Laravel failed_jobs table, keyed by $idColumn.
    public static function fromRecord(
        RawRow $row,
        string $idColumn,
    ): FailedJob {
        $failedAt = \DateTimeImmutable::createFromFormat(
            'Y-m-d H:i:s',
            (string)($row['failed_at'] ?? ''),
            new \DateTimeZone('UTC'),
        );
        return self::logged(
            (string)($row[$idColumn] ?? ''),
            (string)($row['connection'] ?? ''),
            (string)($row['queue'] ?? ''),
            (string)($row['payload'] ?? ''),
            (string)($row['exception'] ?? ''),
            $failedAt is \DateTimeImmutable ? $failedAt->getTimestamp() : 0,
        );
    }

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
