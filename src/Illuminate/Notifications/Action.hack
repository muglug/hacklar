namespace Illuminate\Notifications;

final class Action {
    // Create a new action instance.
    public function __construct(public string $text, public string $url) {}
}
