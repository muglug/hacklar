namespace Hacklar\Test\Laravel\Integration\Console;

use type Hacklar\Test\Laravel\Foundation\Testing\ApplicationTestCase;
use type Illuminate\Console\{Application as Artisan, Command, CommandInput};
use type Illuminate\Foundation\Application;

/**
 * Port of laravel/framework tests/Integration/Console/PromptsValidationTest.php.
 *
 * Laravel Prompts' text() with validate: becomes the command's
 * promptUntilValid() over its output's ask(): a closure validates the
 * answer, and Laravel rules go through validatePrompt(), which takes the
 * rules, messages and attribute names as arguments where Laravel takes
 * literal(...) or a field-keyed array. The field of a field-keyed rule
 * set is validatePrompt()'s $field argument. The application runs in the
 * testing environment, as Testbench's does, so a failed answer fails the
 * command after printing the error rather than asking again.
 */
final class PromptsValidationTest extends ApplicationTestCase {
    <<__Override>>
    public async function createApplication(): Awaitable<Application> {
        $app = await parent::createApplication();
        $app->detectEnvironment(() ==> 'testing');
        $app->extend<Artisan>(($console, $_) ==> {
            $console->resolveCommands(vec[
                new DummyPromptsValidationCommand(),
                new DummyPromptsWithLaravelRulesCommand(),
                new DummyPromptsWithLaravelRulesMessagesAndAttributesCommand(),
                new DummyPromptsWithLaravelRulesCommandWithInlineMessagesAndAttributesCommand(),
            ]);
            return $console;
        });
        return $app;
    }

    public async function testValidationForPrompts(): Awaitable<void> {
        await $this->artisan(nameof DummyPromptsValidationCommand)
            ->expectsQuestion('What is your name?', '')
            ->expectsOutputToContain('Required!')
            ->run();
    }

    public async function testValidationWithLaravelRulesAndNoCustomization(
    ): Awaitable<void> {
        await $this->artisan(nameof DummyPromptsWithLaravelRulesCommand)
            ->expectsQuestion('What is your name?', '')
            ->expectsOutputToContain('The answer field is required.')
            ->run();
    }

    public async function testValidationWithLaravelRulesInlineMessagesAndAttributes(
    ): Awaitable<void> {
        await $this->artisan(
            nameof DummyPromptsWithLaravelRulesCommandWithInlineMessagesAndAttributesCommand,
        )
            ->expectsQuestion('What is your name?', '')
            ->expectsOutputToContain('Your full name is mandatory.')
            ->run();
    }

    public async function testValidationWithLaravelRulesMessagesAndAttributes(
    ): Awaitable<void> {
        await $this->artisan(
            nameof DummyPromptsWithLaravelRulesMessagesAndAttributesCommand,
        )
            ->expectsQuestion('What is your name?', '')
            ->expectsOutputToContain('Your full name is mandatory.')
            ->run();
    }
}

final class DummyPromptsValidationCommand extends Command {
    public function __construct() {
        $this->signature = 'prompts-validation-test';
    }

    <<__Override>>
    public function register(Artisan $artisan): void {
        $this->registerSignature($artisan, async (CommandInput $_) ==> {
            await $this->promptUntilValid(
                () ==> $this->getOutput()->ask('What is your name?'),
                false,
                $value ==> $value === '' ? 'Required!' : null,
            );
        });
    }
}

final class DummyPromptsWithLaravelRulesCommand extends Command {
    public function __construct() {
        $this->signature = 'prompts-laravel-rules-test';
    }

    <<__Override>>
    public function register(Artisan $artisan): void {
        $this->registerSignature($artisan, async (CommandInput $_) ==> {
            await $this->promptUntilValid(
                () ==> $this->getOutput()->ask('What is your name?'),
                false,
                $value ==> $this->validatePrompt($value, 'required'),
            );
        });
    }
}

final class DummyPromptsWithLaravelRulesCommandWithInlineMessagesAndAttributesCommand
    extends Command {
    public function __construct() {
        $this->signature = 'prompts-laravel-rules-inline-test';
    }

    <<__Override>>
    public function register(Artisan $artisan): void {
        $this->registerSignature($artisan, async (CommandInput $_) ==> {
            await $this->promptUntilValid(
                () ==> $this->getOutput()->ask('What is your name?'),
                false,
                $value ==> $this->validatePrompt(
                    $value,
                    'required',
                    dict['name.required' => 'Your :attribute is mandatory.'],
                    dict['name' => 'full name'],
                    'name',
                ),
            );
        });
    }
}

final class DummyPromptsWithLaravelRulesMessagesAndAttributesCommand
    extends Command {
    public function __construct() {
        $this->signature = 'prompts-laravel-rules-messages-attributes-test';
    }

    <<__Override>>
    public function register(Artisan $artisan): void {
        $this->registerSignature($artisan, async (CommandInput $_) ==> {
            await $this->promptUntilValid(
                () ==> $this->getOutput()->ask('What is your name?'),
                false,
                $value ==> $this->validatePrompt(
                    $value,
                    'required',
                    dict[],
                    dict[],
                    'name',
                ),
            );
        });
    }

    <<__Override>>
    protected function validationMessages(): dict<string, string> {
        return dict['name.required' => 'Your :attribute is mandatory.'];
    }

    <<__Override>>
    protected function validationAttributes(): dict<string, string> {
        return dict['name' => 'full name'];
    }
}

<<__EntryPoint>>
async function laravel_integration_console_prompts_validation_test(
): Awaitable<void> {
    await (new PromptsValidationTest())->run();
}
