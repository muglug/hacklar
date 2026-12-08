namespace Illuminate\Auth\Events;

/* HAKANA_IGNORE[UnusedClass] Laravel API. */
final class PasswordReset<TUser as nonnull> {
    public function __construct(public TUser $user) {}
}
