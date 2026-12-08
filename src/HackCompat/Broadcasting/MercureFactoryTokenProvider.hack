namespace HackCompat\Broadcasting;

// Symfony Mercure's Jwt\FactoryTokenProvider: a fresh token with the
// grants from the factory on each call.
final class MercureFactoryTokenProvider implements MercureTokenProvider {
    public function __construct(
        private MercureTokenFactory $factory,
        private vec<MercureGrant> $grants = vec[],
    ) {}

    public function getJwt(): string {
        return $this->factory->create($this->grants);
    }
}
