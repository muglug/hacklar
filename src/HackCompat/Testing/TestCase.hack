namespace HackCompat\Testing;

use namespace HH\Lib\{C, Str};

/**
 * PHPUnit's TestCase, as far as the ported tests use it. Like PHPUnit,
 * run() finds the tests by reflection: public instance methods whose
 * names start with "test" and that return void or Awaitable<void>. A
 * <<DataProvider>> attribute names an instance method whose rows the test
 * runs once each. Each test file's entry point calls run(), which runs
 * every test, reports each failure and then fails the process.
 */
abstract class TestCase extends Assert {
    private static ?TestCase $running = null;
    private string $name = '';

    // The running test method's name, as PHPUnit's name() gives it.
    public function name(): string {
        return $this->name;
    }

    // Calls a method of the test case by name, as setUp hooks found by
    // attribute are called.
    protected function callMethodByName(string $method): mixed {
        return $this->callByName($method, vec[]);
    }

    // Runs before each test, like PHPUnit's setUp.
    protected function setUp(): void {}

    // Runs after each test, even when it fails, like PHPUnit's tearDown.
    protected function tearDown(): void {}

    // Runs one test between setUp() and tearDown(). PHPUnit's setUp and
    // tearDown cannot await, so a test case that must (such as
    // Illuminate\Foundation\Testing\TestCase) overrides this instead.
    protected async function runTest(
        (function(): Awaitable<void>) $test,
    ): Awaitable<void> {
        try {
            $this->setUp();
            await $test();
        } finally {
            $this->tearDown();
        }
    }

    final public async function run(): Awaitable<void> {
        $failures = vec[];
        $count = 0;
        foreach ($this->discover() as list($name, $method, $arguments)) {
            $count++;
            $this->name = $method;
            try {
                await $this->runTest(async () ==> {
                    $result = $this->callByName($method, $arguments);
                    if ($result is Awaitable<_>) await $result;
                });
            } catch (\Throwable $error) {
                $failures[] =
                    $name.': '.\get_class($error).': '.$error->getMessage();
            }
        }
        $class = \get_class($this);
        invariant($count > 0, '%s has no test methods', $class);
        if (!C\is_empty($failures))
            throw new \RuntimeException(Str\format(
                "%s failed %d of %d:\n%s",
                $class,
                C\count($failures),
                $count,
                Str\join($failures, "\n"),
            ));
        echo $class.': '.(string)$count." tests passed\n";
    }

    // Each test run as (label, method, arguments); a data set's label is
    // "method with data set <key>", as PHPUnit names it.
    private function discover(): vec<(string, string, vec<dynamic>)> {
        $runs = vec[];
        $class = new \ReflectionClass(static::class);
        foreach ($class->getMethods() as $method) {
            $name = $method->getName();
            if (!Str\starts_with($name, 'test')) continue;
            $returns = $method->getReturnTypeText();
            // HHVM reports builtin types qualified, as HH\void.
            if ($returns !== 'HH\void' && $returns !== 'HH\Awaitable<HH\void>')
                continue;
            invariant(
                $method->isPublic() && !$method->isStatic(),
                'Test method %s must be public and non-static',
                $name,
            );
            $provider = $method->getAttributeClass(DataProvider::class);
            if ($provider is null) {
                $runs[] = tuple($name, $name, vec[]);
                continue;
            }
            $rows = $this->callByName($provider->method, vec[]);
            foreach ($rows as $key => $row) {
                $arguments = vec[];
                foreach ($row as $argument)
                    $arguments[] = $argument;
                $runs[] = tuple(
                    $name.' with data set '.(string)$key,
                    $name,
                    $arguments,
                );
            }
        }
        return $runs;
    }

    // Tests and providers are found by name, so they are called by name,
    // as HackTest does: the running test is fetched as a dynamic value
    // through running(), and the method is called on that.
    private function callByName(
        string $method,
        /* HAKANA_IGNORE[UnusedParameter] Spread into the dynamic call. */
        vec<dynamic> $arguments,
    ): dynamic {
        self::$running = $this;
        /* HH_IGNORE[12039] Fetched by name. */
        $test = \HH\dynamic_class_meth(static::class, 'running')();
        /* HH_IGNORE[12038] Called by name. */
        /* HAKANA_IGNORE[MixedAnyMethodCall] Called by name. */
        return $test->$method(...$arguments);
    }

    <<__DynamicallyCallable>>
    public static function running(): TestCase {
        return self::$running as nonnull;
    }
}
