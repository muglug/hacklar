namespace Illuminate\Http;

// Laravel's Illuminate\Http\StreamedEvent: a named server-sent event and
// its data, yielded from an eventStream() callback.
final class StreamedEvent {
    public function __construct(public string $event, public mixed $data) {}
}
