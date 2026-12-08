namespace Illuminate\Auth\Events;

/* HAKANA_IGNORE[UnusedClass] Laravel API. */
final class OtherDeviceLogout<TUser as nonnull> {
    use \Illuminate\Queue\SerializesModels;

    public function __construct(public string $guard, public TUser $user) {}
}
