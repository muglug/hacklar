namespace Illuminate\Auth\Events;

final class Attempting {
    public function __construct(
        public string $guard,
        public dict<string, string> $credentials,
        public bool $remember,
    ) {}
}
