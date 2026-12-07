namespace Illuminate\Auth\Events;

final class Login<TUser as nonnull> {
    public function __construct(
        public string $guard,
        public TUser $user,
        public bool $remember,
    ) {}
}
