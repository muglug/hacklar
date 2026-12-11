namespace Illuminate\Database\Eloquent\Casts;

final class Attribute<+T> {
    public bool $withCaching = false;
    public bool $withObjectCaching = true;

    // Create a new attribute accessor. Laravel's also takes a set mutator;
    // mutators are typed attribute setters here (see make()).
    public function __construct(private (function(): T) $get) {}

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
        return ($this->get)();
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
