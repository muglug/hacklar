namespace Illuminate\Support;

use namespace HH\Lib\{C, SecureRandom};

// Decides a result from the chances and, for whole-number odds, out of.
type LotteryResultFactory = (function(num, ?int): bool);

/**
 * Laravel's lottery. Winner and loser callbacks return mixed, since one
 * lottery may run callbacks of different types; without them a draw
 * returns true or false. Laravel's __invoke is `choose()`.
 */
final class Lottery {
    private static ?LotteryResultFactory $resultFactory = null;
    private ?(function(): mixed) $winner = null;
    private ?(function(): mixed) $loser = null;

    // A float below 1 is a probability; otherwise $chances out of $outOf.
    public function __construct(
        private num $chances,
        private ?int $outOf = null,
    ) {
        if ($outOf is null && $chances is float && $chances > 1.0)
            throw new \RuntimeException('Float must not be greater than 1.');
        if ($outOf is nonnull && $outOf < 1)
            throw new \RuntimeException(
                'Lottery "out of" value must be greater than or equal to 1.',
            );
    }

    public static function odds(num $chances, ?int $outOf = null): Lottery {
        return new Lottery($chances, $outOf);
    }

    public function winner((function(): mixed) $callback): this {
        $this->winner = $callback;
        return $this;
    }

    public function loser((function(): mixed) $callback): this {
        $this->loser = $callback;
        return $this;
    }

    // One draw's result, or a vec of $times results.
    public function choose(?int $times = null): mixed {
        if ($times is null) return $this->runCallback();
        $results = vec[];
        for ($i = 0; $i < $times; $i++)
            $results[] = $this->runCallback();
        return $results;
    }

    protected function runCallback(): mixed {
        if ($this->wins()) {
            $winner = $this->winner;
            return $winner is null ? true : $winner();
        }
        $loser = $this->loser;
        return $loser is null ? false : $loser();
    }

    public function wins(): bool {
        return static::resultFactory()($this->chances, $this->outOf);
    }

    protected static function resultFactory(): LotteryResultFactory {
        return self::$resultFactory ??
            (num $chances, ?int $outOf) ==> {
                if ($outOf is null) return SecureRandom\float() < $chances;
                return SecureRandom\int(1, $outOf) <= $chances;
            };
    }

    // Every draw wins, for the callback or until results are normal again.
    public static function alwaysWin(
        ?(function(): void) $callback = null,
    ): void {
        self::setResultFactory(($_, $_) ==> true);
        if ($callback is null) return;
        try {
            $callback();
        } finally {
            static::determineResultNormally();
        }
    }

    public static function alwaysLose(
        ?(function(): void) $callback = null,
    ): void {
        self::setResultFactory(($_, $_) ==> false);
        if ($callback is null) return;
        try {
            $callback();
        } finally {
            static::determineResultNormally();
        }
    }

    public static function fix(
        KeyedContainer<int, bool> $sequence,
        ?LotteryResultFactory $whenMissing = null,
    ): void {
        static::forceResultWithSequence($sequence, $whenMissing);
    }

    // Draw n returns $sequence[n]; a missing index uses $whenMissing, or a
    // normal draw when there is none.
    public static function forceResultWithSequence(
        KeyedContainer<int, bool> $sequence,
        ?LotteryResultFactory $whenMissing = null,
    ): void {
        $next = new \HH\Lib\Ref(0);
        $fallback = $whenMissing ??
            (num $chances, ?int $outOf) ==> {
                $cached = self::$resultFactory;
                self::$resultFactory = null;
                try {
                    return static::resultFactory()($chances, $outOf);
                } finally {
                    self::$resultFactory = $cached;
                }
            };
        self::setResultFactory((num $chances, ?int $outOf) ==> {
            $index = $next->value;
            $next->value++;
            return C\contains_key($sequence, $index)
                ? $sequence[$index]
                : $fallback($chances, $outOf);
        });
    }

    public static function determineResultsNormally(): void {
        static::determineResultNormally();
    }

    public static function determineResultNormally(): void {
        self::$resultFactory = null;
    }

    public static function setResultFactory(
        LotteryResultFactory $factory,
    ): void {
        self::$resultFactory = $factory;
    }
}
