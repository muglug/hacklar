namespace Illuminate\Auth\Events;

final class Validated<TUser as nonnull> {
    use \Illuminate\Queue\SerializesModels;

    public function __construct(public string $guard, public TUser $user) {}
}
