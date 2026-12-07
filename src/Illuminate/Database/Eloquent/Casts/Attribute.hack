namespace Illuminate\Database\Eloquent\Casts;

final class Attribute<+T> {
    public bool $withCaching = false;
    public bool $withObjectCaching = true;

    private function __construct(private (function(): T) $getter) {}

    public static function get<TValue>(
        (function(): TValue) $get,
    ): Attribute<TValue> {
        return self::make($get);
    }

    public static function make<TValue>(
        (function(): TValue) $get,
    ): Attribute<TValue> {
        return new Attribute($get);
    }

    public function value(): T {
        return ($this->getter)();
    }

    public function withoutObjectCaching()[write_props]: this {
        $this->withObjectCaching = false;
        return $this;
    }

    public function shouldCache()[write_props]: this {
        $this->withCaching = true;
        return $this;
    }
}
