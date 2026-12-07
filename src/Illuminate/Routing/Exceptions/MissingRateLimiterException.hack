namespace Illuminate\Routing\Exceptions;

final class MissingRateLimiterException extends \Exception {
    public static function forLimiter(string $limiter): this {
        return new self('Rate limiter ['.$limiter.'] is not defined.');
    }

    public static function forLimiterAndUser(
        string $limiter,
        string $model,
    ): this {
        return
            new self('Rate limiter ['.$model.'::'.$limiter.'] is not defined.');
    }
}
