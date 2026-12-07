namespace Illuminate\Cache\RateLimiting;

final class Unlimited extends GlobalLimit {
    public function __construct() {
        parent::__construct(\PHP_INT_MAX);
    }
}
