namespace HackCompat\Notifications;

/**
 * The notifications table rows of one notifiable, as Laravel's morphMany
 * relation creates them: notifiable_type and notifiable_id identify the
 * notifiable, data is JSON and the timestamps are set on insert. create()
 * returns the inserted row.
 */
final class DatabaseNotificationTable implements DatabaseNotificationStore {
    /* HAKANA_IGNORE[UnusedOptionalParameter] Laravel API. */
    public function __construct(
        private \Hacklar\Executor $db,
        private string $notifiableType,
        private arraykey $notifiableId,
        private string $table = 'notifications',
    ) {}

    public async function create(
        DatabaseNotificationPayload $payload,
    ): Awaitable<dict<string, \HackCompat\Scalar>> {
        $now = (string)\gmdate('Y-m-d H:i:s');
        $data = \json_encode($payload['data']);
        invariant($data is string, 'Cannot encode the notification data');
        $row = dict<string, \HackCompat\Scalar>[
            'id' => $payload['id'],
            'type' => $payload['type'],
            'notifiable_type' => $this->notifiableType,
            'notifiable_id' => $this->notifiableId,
            'data' => $data,
            'read_at' => $payload['read_at'],
            'created_at' => $now,
            'updated_at' => $now,
        ];
        foreach (Shapes::toDict($payload) as $column => $value) {
            if (\HH\Lib\C\contains_key($row, $column) || $column === 'data')
                continue;
            if ($value is null) $row[(string)$column] = null;
            else if ($value is int) $row[(string)$column] = $value;
            else if ($value is float) $row[(string)$column] = $value;
            else if ($value is string) $row[(string)$column] = $value;
        }
        await \Hacklar\Writes::insert($this->db, $this->table, vec[$row]);
        return $row;
    }
}
