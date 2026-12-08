namespace Illuminate\Auth\Events;

final class Registered<TUser as nonnull> {
    public function __construct(public TUser $user) {}
}
