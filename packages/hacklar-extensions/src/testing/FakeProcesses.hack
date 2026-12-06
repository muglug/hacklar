namespace Hacklar\Testing;

use namespace Hacklar;
final class FakeProcesses implements \Hacklar\ProcessRunner {
    private vec<vec<string>> $calls = vec[];
    public function __construct(
        private (function(
            vec<string>,
            \Hacklar\ProcessOptions,
        ): \Hacklar\ProcessResult) $respond,
    ) {}
    public async function run(
        vec<string> $argv,
        \Hacklar\ProcessOptions $options = shape(),
    ): Awaitable<\Hacklar\ProcessResult> {
        $this->calls[] = $argv;
        return ($this->respond)($argv, $options);
    }
    public function calls(): vec<vec<string>> {
        return $this->calls;
    }
}
