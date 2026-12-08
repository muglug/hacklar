namespace Illuminate\Auth\Events;

final class Verified<TUser as nonnull> {
    use \Illuminate\Queue\SerializesModels;

    public function __construct(
        /* HAKANA_IGNORE[UnusedPublicOrProtectedProperty] Laravel API. */
        public TUser $user,
    ) {}
}
