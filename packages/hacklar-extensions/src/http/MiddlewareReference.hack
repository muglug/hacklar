namespace Hacklar;

final class MiddlewareReference {
    private function __construct(private string $name, private bool $group) {}

    public static function alias(string $name): MiddlewareReference {
        return new self($name, false);
    }

    public static function group(string $name): MiddlewareReference {
        return new self($name, true);
    }

    public function name(): string {
        return $this->name;
    }

    public function isGroup(): bool {
        return $this->group;
    }
}
