namespace Illuminate\Auth\Events;

/* HAKANA_IGNORE[UnusedClass] Laravel API. */
final class Verified<TUser as nonnull> {
    public function __construct(public TUser $user) {}
}
