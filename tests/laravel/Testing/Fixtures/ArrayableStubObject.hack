namespace Hacklar\Test\Laravel\Testing\Fixtures;

final class ArrayableStubObject
    implements \Illuminate\Contracts\Support\Arrayable<arraykey, mixed> {
    public function __construct(
        protected dict<arraykey, mixed> $data = dict[],
    ) {}

    public static function make(
        dict<arraykey, mixed> $data = dict[],
    ): ArrayableStubObject {
        return new self($data);
    }

    public function toArray(): dict<arraykey, mixed> {
        return $this->data;
    }
}
