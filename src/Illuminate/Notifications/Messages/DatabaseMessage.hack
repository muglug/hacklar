namespace Illuminate\Notifications\Messages;

final class DatabaseMessage {
    // Create a new database message.
    public function __construct(public dict<string, mixed> $data = dict[]) {}
}
