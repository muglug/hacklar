namespace Illuminate\Routing\Exceptions;

final class MissingRateLimiterException extends \Exception {
    public static function forLimiter(string $limiter): this {
        return new self('Rate limiter ['.$limiter.'] is not defined.');
    }
}
