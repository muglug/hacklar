namespace Illuminate\Cache\RateLimiting;

/* HAKANA_IGNORE[MissingFinalOrAbstract] Laravel global limit descriptors are extensible. */
class GlobalLimit extends Limit {
    public function __construct(int $maxAttempts, int $decaySeconds = 60) {
        parent::__construct('', $maxAttempts, $decaySeconds);
    }
}
