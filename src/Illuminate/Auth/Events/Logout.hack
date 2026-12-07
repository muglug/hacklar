namespace Illuminate\Auth\Events;

final class Logout<TUser as nonnull> {
    public function __construct(public string $guard, public ?TUser $user) {}
}
