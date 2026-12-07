namespace Hacklar;

use namespace HH\Lib\Math;
final class HttpDeadline {
    private int $expiresAt;

    public function __construct(int $milliseconds) {
        invariant($milliseconds > 0, 'HTTP total timeout must be positive');
        $now = \clock_gettime_ns(\CLOCK_MONOTONIC);
        $limit = Math\int_div(Math\INT64_MAX - $now, 1000000);
        $this->expiresAt = $now + Math\minva($milliseconds, $limit) * 1000000;
    }

    public static function timeout(
    ): \Illuminate\Http\Client\ConnectionException {
        return new \Illuminate\Http\Client\ConnectionException(
            'HTTP request deadline exceeded',
            \CURLE_OPERATION_TIMEDOUT,
        );
    }

    public function earlierThan(\Hacklar\HttpDeadline $other): bool {
        return $this->expiresAt < $other->expiresAt;
    }

    public function remainingNanoseconds(): int {
        return $this->expiresAt - \clock_gettime_ns(\CLOCK_MONOTONIC);
    }

    public function remainingMilliseconds(): int {
        $left = $this->remainingNanoseconds();
        if ($left <= 0) throw self::timeout();
        // Native cURL interprets a zero millisecond timeout as unlimited.
        return 1 + Math\int_div($left - 1, 1000000);
    }
}
