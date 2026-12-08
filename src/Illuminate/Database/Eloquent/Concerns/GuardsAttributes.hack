namespace Illuminate\Database\Eloquent\Concerns;

use namespace HH\Lib\{C, Dict, Str, Vec};

trait GuardsAttributes {
    private ?vec<string> $fillable = null;
    private ?vec<string> $guarded = null;
    protected static bool $unguarded = false;

    // Laravel's initializeGuardsAttributes fills $fillable and $guarded from
    // the Fillable, Guarded and Unguarded attributes; generated models
    // declare those through defaultFillable() and defaultGuarded(), which
    // the accessors read, so there is nothing to initialize.
    public function initializeGuardsAttributes(): void {}

    protected function defaultFillable(): vec<string> {
        return vec[];
    }

    protected function defaultGuarded(): vec<string> {
        return vec['*'];
    }

    public function getFillable(): vec<string> {
        return $this->fillable ?? $this->defaultFillable();
    }

    public function fillable(vec<string> $fillable): this {
        $this->fillable = $fillable;
        return $this;
    }

    public function mergeFillable(vec<string> $fillable): this {
        if (C\is_empty($fillable)) return $this;
        return $this->fillable(
            Vec\unique(Vec\concat($this->getFillable(), $fillable)),
        );
    }

    public function getGuarded(): vec<string> {
        return static::isUnguarded()
            ? vec[]
            : ($this->guarded ?? $this->defaultGuarded());
    }

    public function guard(vec<string> $guarded): this {
        $this->guarded = $guarded;
        return $this;
    }

    public function mergeGuarded(vec<string> $guarded): this {
        $current = $this->guarded ?? $this->defaultGuarded();
        return $this->guard(Vec\unique(Vec\concat($current, $guarded)));
    }

    public static function unguard(bool $state = true): void {
        $scope = \Hacklar\MassAssignmentContext::current();
        if ($scope is nonnull) {
            $scope->value = $state;
        } else {
            static::$unguarded = $state;
        }
    }

    public static function reguard(): void {
        static::unguard(false);
    }

    public static function isUnguarded(): bool {
        return \Hacklar\MassAssignmentContext::current()?->value ??
            static::$unguarded;
    }

    public static function unguarded<T>((function(): T) $callback): T {
        if (static::isUnguarded()) return $callback();
        return \Hacklar\MassAssignmentContext::unguarded($callback);
    }

    public function isFillable(string $key): bool {
        if (static::isUnguarded()) return true;
        $fillable = $this->getFillable();
        if (C\contains($fillable, $key)) return true;
        if ($this->isGuarded($key)) return false;
        return C\is_empty($fillable) &&
            !Str\contains($key, '.') &&
            !Str\starts_with($key, '_');
    }

    public function isGuarded(string $key): bool {
        $guarded = $this->getGuarded();
        if (C\is_empty($guarded)) return false;
        if ($guarded === vec['*']) return true;
        $normalized = self::normalizeGuardedKey($key);
        foreach ($guarded as $column) {
            if (self::normalizeGuardedKey($column) === $normalized) return true;
        }
        return !$this->isGuardableColumn($key);
    }

    private static function normalizeGuardedKey(string $key): string {
        return Str\lowercase(
            Str\replace_every($key, dict['-' => '', '_' => '', ' ' => '']),
        );
    }

    protected function isGuardableColumn(string $_key): bool {
        return false;
    }

    public function totallyGuarded(): bool {
        return C\is_empty($this->getFillable()) &&
            $this->getGuarded() === vec['*'];
    }

    protected function fillableFromArray(
        dict<arraykey, mixed> $attributes,
    ): dict<arraykey, mixed> {
        $fillable = $this->getFillable();
        return C\is_empty($fillable) || static::isUnguarded()
            ? $attributes
            : Dict\filter_keys(
                $attributes,
                $key ==> C\contains($fillable, $key),
            );
    }
}
