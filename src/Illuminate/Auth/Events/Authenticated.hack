namespace Illuminate\Auth\Events;

final class Authenticated<TUser as nonnull> {
    public function __construct(public string $guard, public TUser $user) {}
}
