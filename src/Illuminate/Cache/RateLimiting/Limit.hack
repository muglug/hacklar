namespace Illuminate\Cache\RateLimiting;

use type Illuminate\Http\{Request, Response};

type AfterCallback = (function(Response): bool);
type ResponseCallback = (function(Request, dict<string, int>): Response);

/* HAKANA_IGNORE[MissingFinalOrAbstract] Laravel limit descriptors are extensible. */
class Limit {
    public ?AfterCallback $afterCallback = null;
    public ?ResponseCallback $responseCallback = null;

    public function __construct(
        public arraykey $key = '',
        public int $maxAttempts = 60,
        public int $decaySeconds = 60,
    ) {}

    public static function perSecond(
        int $maxAttempts,
        int $decaySeconds = 1,
    ): Limit {
        return new self('', $maxAttempts, $decaySeconds);
    }

    public static function perMinute(
        int $maxAttempts,
        int $decayMinutes = 1,
    ): Limit {
        return self::perMinutes($decayMinutes, $maxAttempts);
    }

    public static function perMinutes(
        int $decayMinutes,
        int $maxAttempts,
    ): Limit {
        return new self('', $maxAttempts, 60 * $decayMinutes);
    }

    public static function perHour(
        int $maxAttempts,
        int $decayHours = 1,
    ): Limit {
        return self::perMinutes(60 * $decayHours, $maxAttempts);
    }

    public static function perDay(int $maxAttempts, int $decayDays = 1): Limit {
        return self::perHour($maxAttempts, 24 * $decayDays);
    }

    public static function none(): Unlimited {
        return new Unlimited();
    }

    public function by(arraykey $key): this {
        $this->key = $key;
        return $this;
    }

    public function after(AfterCallback $callback): this {
        $this->afterCallback = $callback;
        return $this;
    }

    public function response(ResponseCallback $callback): this {
        $this->responseCallback = $callback;
        return $this;
    }

    public function fallbackKey(): string {
        $key = (string)$this->key;
        $prefix = $key === '' || $key === '0' ? '' : $key.':';
        return $prefix.
            'attempts:'.
            (string)$this->maxAttempts.
            ':decay:'.
            (string)$this->decaySeconds;
    }
}
