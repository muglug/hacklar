namespace Hacklar\Test\Laravel\Console;

use type Hacklar\OptionType;
use type Hacklar\Test\Laravel\TestCase;
use type HackCompat\Console\{InputArgument, InputOption};
use type HH\Lib\IO\MemoryHandle;
use type Illuminate\Console\{CommandInput, OutputStyle};

/**
 * Port of laravel/framework tests/Console/PromptsForMissingInputTest.php.
 *
 * didReceiveOptions() takes the CommandInput, which holds only the options
 * given on the command line (parsed against the stub's option spec), where
 * Laravel builds an ArrayInput against the definition. The anonymous stub
 * is the named PromptsForMissingInputStub, which supplies the trait's
 * abstract output accessors and exposes didReceiveOptions() as
 * receivedOptions(), as a Hack trait use cannot widen its visibility.
 */
final class PromptsForMissingInputTest extends TestCase {
    public function testDidReceiveOptionsReturnsFalseWhenAllOptionsMatchTheirDefaults(
    ): void {
        $stub = new PromptsForMissingInputStub(self::output());

        self::assertFalse($stub->receivedOptions(self::input(vec[])));
    }

    public function testDidReceiveOptionsReturnsTrueWhenAnOptionDiffersFromItsDefault(
    ): void {
        $stub = new PromptsForMissingInputStub(self::output());

        self::assertTrue($stub->receivedOptions(self::input(vec['--force'])));
    }

    private static function input(vec<string> $tokens): CommandInput {
        return CommandInput::parse(
            $tokens,
            dict['force' => OptionType::FLAG, 'name' => OptionType::VALUE],
            self::output(),
        );
    }

    private static function output(): OutputStyle {
        return OutputStyle::scripted(
            new MemoryHandle(),
            new MemoryHandle(),
            new MemoryHandle(),
            false,
        );
    }
}

final class PromptsForMissingInputStub {
    use \Illuminate\Console\Concerns\PromptsForMissingInput;

    public function __construct(private OutputStyle $output) {}

    // Upstream's didReceiveOptions as public: Hack trait uses cannot
    // change a method's visibility.
    public function receivedOptions(CommandInput $input): bool {
        return $this->didReceiveOptions($input);
    }

    public function getDefinition(
    ): (string, vec<InputArgument>, vec<InputOption>) {
        return tuple(
            'stub',
            vec[],
            vec[
                new InputOption('force', null, InputOption::VALUE_NONE),
                new InputOption(
                    'name',
                    null,
                    InputOption::VALUE_OPTIONAL,
                    '',
                    'default-name',
                ),
            ],
        );
    }

    public function getOutput(): OutputStyle {
        return $this->output;
    }

    public function outputComponents(
    ): \Illuminate\Console\View\Components\Factory {
        return new \Illuminate\Console\View\Components\Factory($this->output);
    }
}

<<__EntryPoint>>
async function laravel_console_prompts_for_missing_input_test(
): Awaitable<void> {
    await (new PromptsForMissingInputTest())->run();
}
