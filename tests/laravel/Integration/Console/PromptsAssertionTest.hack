namespace Hacklar\Test\Laravel\Integration\Console;

use namespace HH\Lib\{C, Str};
use type Hacklar\Test\Laravel\Foundation\Testing\ApplicationTestCase;
use type HackCompat\Console\Components;
use type HackCompat\Testing\AssertionFailedError;
use type Illuminate\Console\Application as Artisan;
use type Illuminate\Foundation\Application;
use type Illuminate\Testing\PendingCommand;

/**
 * Port of laravel/framework tests/Integration/Console/PromptsAssertionTest.php.
 *
 * There is no Laravel Prompts port: the commands ask through the
 * OutputStyle they are given, so text() is ask(), password() is secret(),
 * confirm() is confirm(), select() is choice() over a list or select()
 * over ConsoleItem value/label pairs (the associative form), multiselect()
 * is multiSelect(), and table() writes Components::tableLines(), which
 * expectsTable() expects. The commands are registered on the console with
 * interactive(). Choice expectations list the labels that were offered,
 * where Laravel's associative form lists value => label pairs. A table
 * that was not printed fails with expectsTable()'s 'Output "..." was not
 * printed.' (its rows are expected lines), where expectsPromptsTable()
 * fails with 'Output does not contain "...'.
 *
 * Left out:
 * - testAssertionForPausePrompt, testAssertionForTextareaPrompt,
 *   testAssertionForNumberPrompt, testAssertionForSuggestPrompt,
 *   testAssertionForAutocompletePrompt, testAssertionForSearchPrompt,
 *   testAssertionForMultisearchPrompt,
 *   testAssertionForSelectPromptFollowedByMultisearchPrompt: pause(),
 *   textarea(), number(), suggest(), search() and multisearch() have no
 *   counterpart in OutputStyle (askWithCompletion() asks without offering
 *   the choices to the fake).
 * - testAlternativeAssertionForSelectPromptWithAnAssociativeArray: the
 *   offered choices are the labels, so a list of values and labels is not
 *   the same set.
 * - testAssertionForNotePrompts, testAssertionForMissingNotePrompt:
 *   expectsPromptsIntro() and its siblings are not ported.
 */
final class PromptsAssertionTest extends ApplicationTestCase {
    <<__Override>>
    public async function createApplication(): Awaitable<Application> {
        $app = await parent::createApplication();
        $app->extend<Artisan>(($console, $_) ==> {
            self::registerCommands($console);
            return $console;
        });
        return $app;
    }

    private static function registerCommands(Artisan $console): void {
        $console->interactive('test:text', 0, 0, async ($_, $io) ==> {
            await $io->line(await $io->ask('What is your name?', 'John'));
        });
        $console->interactive('test:password', 0, 0, async ($_, $io) ==> {
            $name = await $io->secret('What is your password?');
            await $io->line($name);
        });
        $console->interactive('test:confirm', 0, 0, async ($_, $io) ==> {
            $confirmed = await $io->confirm('Is your name John?');
            await $io->line(
                $confirmed ? 'Your name is John.' : 'Your name is not John.',
            );
        });
        $console->interactive('test:select', 0, 0, async ($_, $io) ==> {
            $name =
                await $io->choice('What is your name?', vec['John', 'Jane']);
            await $io->line('Your name is '.$name.'.');
        });
        $console->interactive('test:select-assoc', 0, 0, async ($_, $io) ==> {
            $name = await $io->select('What is your name?', vec[
                shape('value' => 'john', 'label' => 'John'),
                shape('value' => 'jane', 'label' => 'Jane'),
            ]);
            await $io->line('Your name is '.$name.'.');
        });
        $console->interactive(
            'test:multiselect-required',
            0,
            0,
            async ($_, $io) ==> {
                $names = await $io->multiSelect(
                    'Which names do you like?',
                    self::names(),
                    keyset[],
                    true,
                );
                await $io->line('You like '.Str\join($names, ', ').'.');
            },
        );
        $console->interactive('test:multiselect', 0, 0, async ($_, $io) ==> {
            $names = await $io->multiSelect(
                'Which names do you like?',
                self::names(),
                keyset[],
                false,
            );
            await $io->line(
                C\is_empty($names)
                    ? 'You like nobody.'
                    : 'You like '.Str\join($names, ', ').'.',
            );
        });
        $console->interactive('test:unexpected', 0, 0, async ($_, $io) ==> {
            await $io->confirm('Is your name John?');
        });
        $console->interactive('test:table', 0, 0, async ($_, $io) ==> {
            foreach (
                Components::tableLines(
                    vec['Name', 'Email'],
                    vec[
                        vec['Taylor Otwell', 'taylor@laravel.com'],
                        vec['Jess Archer', 'jess@laravel.com'],
                    ],
                ) as $line
            )
                await $io->line($line);
        });
        $console->interactive('test:table-one', 0, 0, async ($_, $io) ==> {
            foreach (
                Components::tableLines(
                    vec['Name', 'Email'],
                    vec[vec['Taylor Otwell', 'taylor@laravel.com']],
                ) as $line
            )
                await $io->line($line);
        });
    }

    private static function names(): vec<\Hacklar\ConsoleItem<string>> {
        $items = vec[];
        foreach (vec['John', 'Jane', 'Sally', 'Jack'] as $name)
            $items[] = shape('value' => $name, 'label' => $name);
        return $items;
    }

    private static async function assertFails(
        string $message,
        PendingCommand $command,
    ): Awaitable<void> {
        try {
            await $command->run();
        } catch (AssertionFailedError $e) {
            self::assertStringContainsString($message, $e->getMessage());
            return;
        }
        self::fail('Failed asserting that the command failed with: '.$message);
    }

    public async function testAssertionForTextPrompt(): Awaitable<void> {
        await $this->artisan('test:text')
            ->expectsQuestion('What is your name?', 'Jane')
            ->expectsOutput('Jane')
            ->run();
    }

    public async function testAssertionForPasswordPrompt(): Awaitable<void> {
        await $this->artisan('test:password')
            ->expectsQuestion('What is your password?', 'secret')
            ->expectsOutput('secret')
            ->run();
    }

    public async function testAssertionForConfirmPrompt(): Awaitable<void> {
        await $this->artisan('test:confirm')
            ->expectsConfirmation('Is your name John?', 'no')
            ->expectsOutput('Your name is not John.')
            ->run();

        await $this->artisan('test:confirm')
            ->expectsConfirmation('Is your name John?', 'yes')
            ->expectsOutput('Your name is John.')
            ->run();
    }

    public async function testAssertionForSelectPromptWithAList(
    ): Awaitable<void> {
        await $this->artisan('test:select')
            ->expectsChoice('What is your name?', 'Jane', vec['John', 'Jane'])
            ->expectsOutput('Your name is Jane.')
            ->run();
    }

    public async function testAssertionForSelectPromptWithAnAssociativeArray(
    ): Awaitable<void> {
        await $this->artisan('test:select-assoc')
            ->expectsChoice('What is your name?', 'jane', vec['John', 'Jane'])
            ->expectsOutput('Your name is jane.')
            ->run();
    }

    public async function testAssertionForRequiredMultiselectPrompt(
    ): Awaitable<void> {
        await $this->artisan('test:multiselect-required')
            ->expectsChoice(
                'Which names do you like?',
                vec['John', 'Jane'],
                vec['John', 'Jane', 'Sally', 'Jack'],
            )
            ->expectsOutput('You like John, Jane.')
            ->run();
    }

    public async function testAssertionForOptionalMultiselectPrompt(
    ): Awaitable<void> {
        await $this->artisan('test:multiselect')
            ->expectsChoice(
                'Which names do you like?',
                vec['John', 'Jane'],
                vec['John', 'Jane', 'Sally', 'Jack'],
            )
            ->expectsOutput('You like John, Jane.')
            ->run();

        await $this->artisan('test:multiselect')
            ->expectsChoice(
                'Which names do you like?',
                vec['None'],
                vec['John', 'Jane', 'Sally', 'Jack'],
            )
            ->expectsOutput('You like nobody.')
            ->run();
    }

    public function testAssertionForSelectPromptWithDifferentOptions(
    ): Awaitable<void> {
        return self::assertFails(
            'Question "What is your name?" has different options.',
            $this->artisan('test:select-assoc')
                ->expectsChoice(
                    'What is your name?',
                    'jane',
                    vec['John', 'Sally'],
                ),
        );
    }

    public function testAssertionForUnexpectedPrompt(): Awaitable<void> {
        return self::assertFails(
            'Unexpected question "Is your name John?" was asked.',
            $this->artisan('test:unexpected'),
        );
    }

    public async function testAssertionForTablePrompt(): Awaitable<void> {
        await $this->artisan('test:table')
            ->expectsTable(
                vec['Name', 'Email'],
                vec[
                    vec['Taylor Otwell', 'taylor@laravel.com'],
                    vec['Jess Archer', 'jess@laravel.com'],
                ],
            )
            ->run();
    }

    public function testAssertionForDifferentTablePrompt(): Awaitable<void> {
        return self::assertFails(
            'was not printed.',
            $this->artisan('test:table-one')
                ->expectsTable(
                    vec['Name', 'Email'],
                    vec[vec['Jess Archer', 'jess@laravel.com']],
                ),
        );
    }
}

<<__EntryPoint>>
async function laravel_integration_console_prompts_assertion_test(
): Awaitable<void> {
    await (new PromptsAssertionTest())->run();
}
