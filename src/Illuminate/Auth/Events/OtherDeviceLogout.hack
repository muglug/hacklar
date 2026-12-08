namespace Illuminate\Auth\Events;

/* HAKANA_IGNORE[UnusedClass] Laravel API. */
final class OtherDeviceLogout<TUser as nonnull> {
    public function __construct(public string $guard, public TUser $user) {}
}
