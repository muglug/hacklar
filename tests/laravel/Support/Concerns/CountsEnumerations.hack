namespace Hacklar\Test\Laravel\Support\Concerns;

use type HH\Lib\Ref;
use type Illuminate\Support\LazyCollection;

/**
 * Port of laravel/framework tests/Support/Concerns/CountsEnumerations.php.
 *
 * makeGeneratorFunctionWithRecorder always records ten numbers, the
 * upstream default no caller changes. The enumeration counts are Refs, as Hack closures capture by value, and
 * the recorder is a Ref of a vec rather than a Collection. The default
 * collections are LazyCollection::times() with an identity callback, as
 * the callback is required here.
 */
trait CountsEnumerations {
    require extends \Hacklar\Test\Laravel\TestCase;

    protected function makeGeneratorFunctionWithRecorder(
    ): ((function(): \Generator<int, int, void>), Ref<vec<int>>) {
        $numbers = 10;
        $recorder = new Ref(vec[]);
        $generatorFunction = (): \Generator<int, int, void> ==> {
            for ($i = 1; $i <= $numbers; $i++) {
                $recorder->value[] = $i;
                yield $i - 1 => $i;
            }
        };
        return tuple($generatorFunction, $recorder);
    }

    protected function assertDoesNotEnumerate(
        (function(LazyCollection<int, int>): mixed) $executor,
    ): void {
        $this->assertEnumerates(0, $executor);
    }

    protected function assertDoesNotEnumerateCollection<Tk as arraykey, Tv>(
        LazyCollection<Tk, Tv> $collection,
        (function(LazyCollection<Tk, Tv>): mixed) $executor,
    ): void {
        $this->assertEnumeratesCollection($collection, 0, $executor);
    }

    protected function assertEnumerates(
        int $count,
        (function(LazyCollection<int, int>): mixed) $executor,
    ): void {
        $this->assertEnumeratesCollection(
            LazyCollection::times(100, $i ==> $i),
            $count,
            $executor,
        );
    }

    protected function assertEnumeratesCollection<Tk as arraykey, Tv>(
        LazyCollection<Tk, Tv> $collection,
        int $count,
        (function(LazyCollection<Tk, Tv>): mixed) $executor,
    ): void {
        $enumerated = new Ref(0);
        $data = $this->countEnumerations($collection, $enumerated);
        $executor($data);
        $this->assertEnumerations($count, $enumerated->value);
    }

    protected function assertEnumeratesOnce(
        (function(LazyCollection<int, int>): mixed) $executor,
    ): void {
        $this->assertEnumeratesCollectionOnce(
            LazyCollection::times(10, $i ==> $i),
            $executor,
        );
    }

    protected function assertEnumeratesCollectionOnce<Tk as arraykey, Tv>(
        LazyCollection<Tk, Tv> $collection,
        (function(LazyCollection<Tk, Tv>): mixed) $executor,
    ): void {
        $enumerated = new Ref<int>(0);
        $count = $collection->count();
        $collection = $this->countEnumerations($collection, $enumerated);
        $executor($collection);
        if ($count !== $enumerated->value)
            self::fail(
                $count > $enumerated->value
                    ? 'Failed to enumerate in full.'
                    : 'Enumerated more than once.',
            );
    }

    protected function assertEnumerations(int $expected, int $actual): void {
        if ($expected !== $actual)
            self::fail(
                'Failed asserting that '.
                (string)$actual.
                ' items that were enumerated matches expected '.
                (string)$expected.
                '.',
            );
    }

    protected function countEnumerations<Tk as arraykey, Tv>(
        LazyCollection<Tk, Tv> $collection,
        Ref<int> $count,
    ): LazyCollection<Tk, Tv> {
        return $collection->tapEach(($_, $_) ==> {
            $count->value++;
        });
    }
}
