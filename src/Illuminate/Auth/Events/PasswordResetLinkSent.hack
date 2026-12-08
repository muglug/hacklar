namespace Illuminate\Auth\Events;

final class PasswordResetLinkSent<TUser as nonnull> {
    use \Illuminate\Queue\SerializesModels;

    /* HAKANA_IGNORE[UnusedPublicOrProtectedProperty] Laravel API. */
    public function __construct(public TUser $user) {}
}
