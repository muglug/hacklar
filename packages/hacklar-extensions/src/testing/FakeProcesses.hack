namespace Lara\Testing;

use namespace Lara;
final class FakeProcesses implements \Lara\ProcessRunner {
    private vec<vec<string>> $calls = vec[];
    public function __construct(
        private (function(
            vec<string>,
            \Lara\ProcessOptions,
        ): \Lara\ProcessResult) $respond,
    ) {}
    public async function run(
        vec<string> $argv,
        \Lara\ProcessOptions $options = shape(),
    ): Awaitable<\Lara\ProcessResult> {
        $this->calls[] = $argv;
        return ($this->respond)($argv, $options);
    }
    public function calls(): vec<vec<string>> {
        return $this->calls;
    }
}
