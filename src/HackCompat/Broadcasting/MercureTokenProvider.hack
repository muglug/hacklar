namespace HackCompat\Broadcasting;

// Symfony Mercure's Jwt\TokenProviderInterface: the JWT a publisher sends.
interface MercureTokenProvider {
    public function getJwt(): string;
}
