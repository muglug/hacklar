namespace App;

/**
 * The announce job's event: broadcast at once on the private and presence
 * announcements channels, with the message and the Inertia props of the
 * page that shows it.
 */
final class Announcement
    implements
        \Illuminate\Contracts\Broadcasting\ShouldBroadcastNow,
        \HackCompat\Broadcasting\HasBroadcastName,
        \HackCompat\Broadcasting\HasBroadcastPayload {
    public function __construct(public string $message) {}

    public function broadcastOn(): vec<\Illuminate\Broadcasting\Channel> {
        return vec[
            new \Illuminate\Broadcasting\PrivateChannel('announcements'),
            new \Illuminate\Broadcasting\PresenceChannel('announcements'),
        ];
    }

    public function broadcastAs(): string {
        return 'Announcement';
    }

    public function broadcastWith(): ?dict<string, mixed> {
        return dict[
            'message' => $this->message,
            '__inertia' =>
                shape('props' => dict['announcement' => $this->message]),
        ];
    }
}
