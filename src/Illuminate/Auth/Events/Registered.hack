namespace Illuminate\Auth\Events;

final class Registered<TUser as nonnull> {
    use \Illuminate\Queue\SerializesModels;

    public function __construct(public TUser $user) {}
}
