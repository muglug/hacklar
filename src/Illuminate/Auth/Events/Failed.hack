namespace Illuminate\Auth\Events;

final class Failed<TUser as nonnull> {
    public function __construct(
        public string $guard,
        public ?TUser $user,
        public dict<string, string> $credentials,
    ) {}
}
