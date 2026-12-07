namespace Illuminate\Auth\Events;

final class Validated<TUser as nonnull> {
    public function __construct(public string $guard, public TUser $user) {}
}
