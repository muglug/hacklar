namespace Illuminate\Queue\Jobs;

/**
 * Laravel's read-only view of a job waiting on, delayed on or reserved
 * from a queue, as the queue inspection methods list them. The payload is
 * Laravel's payload array: for a delivery a driver holds, the job name is
 * its displayName and job, and data is the job's own payload string.
 * createdAt is a Unix timestamp where Laravel holds a Carbon instance.
 */
final class InspectedJob {
    public function __construct(
        public ?string $uuid,
        public ?string $queue,
        public ?string $name,
        public int $attempts,
        /* HAKANA_IGNORE[UnusedPublicOrProtectedProperty] Laravel API. */
        public dict<string, mixed> $payload = dict[],
        public ?int $createdAt = null,
    ) {}

    // Create an inspected job from a raw JSON payload.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public static function fromPayload(
        string $payload,
        ?int $attempts = null,
        ?string $queue = null,
    ): InspectedJob {
        $decoded = \json_decode($payload, true, 512, \JSON_FB_HACK_ARRAYS);
        $fields = dict[];
        if ($decoded is KeyedContainer<_, _>)
            foreach ($decoded as $key => $value)
                $fields[(string)$key] = $value;
        $uuid = $fields['uuid'] ?? null;
        $name = $fields['displayName'] ?? null;
        $createdAt = $fields['createdAt'] ?? null;
        $stored = $fields['attempts'] ?? null;
        return new InspectedJob(
            $uuid is string ? $uuid : null,
            $queue,
            $name is string ? $name : null,
            $attempts ?? ($stored is int ? $stored : 0),
            $fields,
            $createdAt is int ? $createdAt : null,
        );
    }
}
