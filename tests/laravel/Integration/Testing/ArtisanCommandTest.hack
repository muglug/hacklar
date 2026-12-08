namespace Hacklar\Test\Laravel\Integration\Testing;

use type Hacklar\Test\Laravel\Foundation\Testing\ApplicationTestCase;
use type HackCompat\Console\Components;
use type HackCompat\Testing\AssertionFailedError;
use type Illuminate\Console\Application as Artisan;
use type Illuminate\Foundation\Application;
use type Illuminate\Testing\{Assert, PendingCommand};

/**
 * Port of laravel/framework tests/Integration/Testing/ArtisanCommandTest.php.
 *
 * Hack differences:
 * - The closure commands are registered on the application's console with
 *   interactive(), and write through the OutputStyle they are given;
 *   Laravel's Artisan::command() closures are bound to a command. info()
 *   is a plain line, as the fake output is not decorated, and table() is
 *   Components::tableLines() written line by line, as Command::table()
 *   writes it.
 * - A pending command runs when its run() is awaited, not when it is
 *   destroyed, and parameters are command-line tokens ('exit 0',
 *   '--no-interaction').
 * - The exit command fails with Hacklar\CommandFailed to return its code,
 *   as closure commands return no status.
 * - expectExceptionObject() checks that the failure message contains the
 *   expected one, as PHPUnit does; assertion messages here keep the
 *   comparison after them.
 * - expectsConfirmation('...', true): Laravel lowercases the answer, so
 *   true answers "no"; the port passes 'no'.
 *
 * Left out:
 * - test_console_command_returns_code_with_disabled_mocking,
 *   test_mock_console_command_returns_pending_command_with_disabled_mocking:
 *   withoutMockingConsoleOutput() is not ported (artisan() always returns
 *   the PendingCommand); realArtisan() is covered.
 */
final class ArtisanCommandTest extends ApplicationTestCase {
    <<__Override>>
    public async function createApplication(): Awaitable<Application> {
        $app = await parent::createApplication();
        $app->container()->extend<Artisan>(($console, $_) ==> {
            self::registerCommands($console, $this);
            return $console;
        });
        return $app;
    }

    private static function registerCommands(
        Artisan $console,
        ArtisanCommandTest $test,
    ): void {
        $console->interactive('survey', 0, 0, async ($_, $io) ==> {
            $name = await $io->ask('What is your name?');
            $language = await $io->choice(
                'Which language do you prefer?',
                vec['PHP', 'Ruby', 'Python'],
            );
            await $io->line(
                'Your name is '.$name.' and you prefer '.$language.'.',
            );
        });
        $console->interactive('slim', 0, 0, async ($_, $io) ==> {
            await $io->line(await $io->ask('Who?'));
            await $io->line(await $io->ask('What?'));
            await $io->line(await $io->ask('Huh?'));
        });
        $console->interactive('interactions', 0, 0, async ($_, $io) ==> {
            await $io->ask('What is your name?');
            await $io->choice(
                'Which language do you prefer?',
                vec['PHP', 'PHP', 'PHP'],
            );
            foreach (
                Components::tableLines(
                    vec['Name', 'Email'],
                    vec[vec['Taylor Otwell', 'taylor@laravel.com']],
                ) as $line
            )
                await $io->line($line);
            await $io->confirm('Do you want to continue?', true);
        });
        $console->interactive('exit CODE', 1, 1, async ($args, $_) ==> {
            $code = (int)$args[0];
            if ($code !== 0) throw new \Hacklar\CommandFailed('', $code);
        });
        $console->interactive('contains', 0, 0, async ($_, $io) ==> {
            await $io->line('My name is Taylor Otwell');
        });
        $console->interactive('zero', 0, 0, async ($_, $io) ==> {
            await $io->line('0');
        });
        $console->interactive('new-england', 0, 0, async ($_, $io) ==> {
            await $io->line(
                'The region of New England consists of the following states:',
            );
            foreach (
                vec[
                    'Connecticut',
                    'Maine',
                    'Massachusetts',
                    'New Hampshire',
                    'Rhode Island',
                    'Vermont',
                ] as $state
            )
                await $io->line($state);
        });
        $console->interactive('swallow', 0, 0, async ($_, $io) ==> {
            try {
                await $io->ask('Who?');
            } catch (\Throwable $_) {
            }
        });
        $console->interactive('outer', 0, 0, async ($_, $io) ==> {
            await $io->line('Outer');
            await $test->artisan('contains')
                ->expectsOutput('My name is Taylor Otwell')
                ->run();
            await $io->line('Done');
        });
    }

    // Laravel's expectExceptionObject(new AssertionFailedError($message)).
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

    public async function test_console_command_that_passes(): Awaitable<void> {
        await $this->artisan('exit', vec['0'])->assertOk()->run();
    }

    public function test_console_command_that_fails(): Awaitable<void> {
        return self::assertFails(
            'Expected status code 0 but received 1.',
            $this->artisan('exit', vec['1'])->assertOk(),
        );
    }

    public async function test_console_command_that_passes_with_output(
    ): Awaitable<void> {
        await $this->artisan('survey')
            ->expectsQuestion('What is your name?', 'Taylor Otwell')
            ->expectsQuestion('Which language do you prefer?', 'PHP')
            ->expectsOutput('Your name is Taylor Otwell and you prefer PHP.')
            ->doesntExpectOutput(
                'Your name is Taylor Otwell and you prefer Ruby.',
            )
            ->assertExitCode(0)
            ->run();
    }

    public async function test_console_command_that_passes_with_repeating_output(
    ): Awaitable<void> {
        await $this->artisan('slim')
            ->expectsQuestion('Who?', 'Taylor')
            ->expectsQuestion('What?', 'Taylor')
            ->expectsQuestion('Huh?', 'Taylor')
            ->expectsOutput('Taylor')
            ->doesntExpectOutput('Otwell')
            ->expectsOutput('Taylor')
            ->expectsOutput('Taylor')
            ->assertExitCode(0)
            ->run();
    }

    public function test_console_command_that_fails_from_unexpected_output(
    ): Awaitable<void> {
        return self::assertFails(
            'Output "Your name is Taylor Otwell and you prefer PHP." was printed.',
            $this->artisan('survey')
                ->expectsQuestion('What is your name?', 'Taylor Otwell')
                ->expectsQuestion('Which language do you prefer?', 'PHP')
                ->doesntExpectOutput(
                    'Your name is Taylor Otwell and you prefer PHP.',
                )
                ->assertExitCode(0),
        );
    }

    public function test_console_command_that_fails_from_unexpected_output_substring(
    ): Awaitable<void> {
        return self::assertFails(
            'Output "Taylor Otwell" was printed.',
            $this->artisan('contains')
                ->doesntExpectOutputToContain('Taylor Otwell')
                ->assertExitCode(0),
        );
    }

    public function test_console_command_that_fails_from_zero_as_unexpected_output(
    ): Awaitable<void> {
        return self::assertFails(
            'Output "0" was printed.',
            $this->artisan('zero')->doesntExpectOutput('0')->assertExitCode(0),
        );
    }

    public function test_console_command_that_fails_from_zero_as_unexpected_output_substring(
    ): Awaitable<void> {
        return self::assertFails(
            'Output "0" was printed.',
            $this->artisan('zero')
                ->doesntExpectOutputToContain('0')
                ->assertExitCode(0),
        );
    }

    public function test_console_command_that_fails_from_missing_output(
    ): Awaitable<void> {
        return self::assertFails(
            'Output "Your name is Taylor Otwell and you prefer PHP." was not printed.',
            $this->artisan('survey')
                ->expectsQuestion('What is your name?', 'Taylor Otwell')
                ->expectsQuestion('Which language do you prefer?', 'Ruby')
                ->expectsOutput(
                    'Your name is Taylor Otwell and you prefer PHP.',
                )
                ->assertExitCode(0),
        );
    }

    public function test_console_command_that_fails_from_exit_code_mismatch(
    ): Awaitable<void> {
        return self::assertFails(
            'Expected status code 1 but received 0.',
            $this->artisan('survey')
                ->expectsQuestion('What is your name?', 'Taylor Otwell')
                ->expectsQuestion('Which language do you prefer?', 'PHP')
                ->assertExitCode(1),
        );
    }

    public function test_console_command_that_fails_from_unordered_output(
    ): Awaitable<void> {
        return self::assertFails(
            'Output "Danger" was printed before "Otwell".',
            $this->artisan('slim')
                ->expectsQuestion('Who?', 'Taylor')
                ->expectsQuestion('What?', 'Danger')
                ->expectsQuestion('Huh?', 'Otwell')
                ->expectsOutput('Taylor')
                ->expectsOutput('Otwell')
                ->expectsOutput('Danger')
                ->assertExitCode(0),
        );
    }

    public function test_console_command_that_fails_from_unexpected_question(
    ): Awaitable<void> {
        return self::assertFails(
            'Unexpected question "What?" was asked.',
            $this->artisan('slim')->expectsQuestion('Who?', 'Taylor'),
        );
    }

    public function test_console_command_that_fails_from_unasked_question(
    ): Awaitable<void> {
        return self::assertFails(
            'Question "When?" was not asked.',
            $this->artisan('slim')
                ->expectsQuestion('Who?', 'Taylor')
                ->expectsQuestion('What?', 'Danger')
                ->expectsQuestion('Huh?', 'Otwell')
                ->expectsQuestion('When?', 'Now'),
        );
    }

    public function test_console_command_that_fails_from_unordered_questions(
    ): Awaitable<void> {
        return self::assertFails(
            'Question "What?" was asked before "Huh?".',
            $this->artisan('slim')
                ->expectsQuestion('Who?', 'Taylor')
                ->expectsQuestion('Huh?', 'Otwell')
                ->expectsQuestion('What?', 'Danger'),
        );
    }

    public function test_console_command_that_fails_from_unexpected_question_the_command_swallows(
    ): Awaitable<void> {
        return self::assertFails(
            'Unexpected question "Who?" was asked.',
            $this->artisan('swallow'),
        );
    }

    public async function test_console_command_that_passes_if_the_output_contains(
    ): Awaitable<void> {
        await $this->artisan('contains')
            ->expectsOutputToContain('Taylor Otwell')
            ->assertExitCode(0)
            ->run();
    }

    public async function test_console_command_that_passes_if_outputs_something(
    ): Awaitable<void> {
        await $this->artisan('contains')
            ->expectsOutput()
            ->assertExitCode(0)
            ->run();
    }

    public async function test_console_command_that_passes_if_outputs_is_something_and_is_the_expected_output(
    ): Awaitable<void> {
        await $this->artisan('contains')
            ->expectsOutput()
            ->expectsOutput('My name is Taylor Otwell')
            ->assertExitCode(0)
            ->run();
    }

    public function test_console_command_that_fail_if_doesnt_output_something(
    ): Awaitable<void> {
        return self::assertFails(
            'No output was printed.',
            $this->artisan('exit', vec['0'])
                ->expectsOutput()
                ->assertExitCode(0),
        );
    }

    public function test_console_command_that_fail_if_doesnt_output_something_and_is_not_the_expected_output(
    ): Awaitable<void> {
        return self::assertFails(
            'Output "My name is Taylor Otwell" was not printed.',
            $this->artisan('exit', vec['0'])
                ->expectsOutput()
                ->expectsOutput('My name is Taylor Otwell')
                ->assertExitCode(0),
        );
    }

    public async function test_console_command_that_passes_if_does_not_output_anything(
    ): Awaitable<void> {
        await $this->artisan('exit', vec['0'])
            ->doesntExpectOutput()
            ->assertExitCode(0)
            ->run();
    }

    public async function test_console_command_that_passes_if_does_not_output_anything_and_is_not_the_expected_output(
    ): Awaitable<void> {
        await $this->artisan('exit', vec['0'])
            ->doesntExpectOutput()
            ->doesntExpectOutput('My name is Taylor Otwell')
            ->assertExitCode(0)
            ->run();
    }

    public async function test_console_command_that_passes_if_expects_output_and_there_is_interactions(
    ): Awaitable<void> {
        await $this->artisan('interactions', vec['--no-interaction'])
            ->expectsOutput()
            ->expectsQuestion('What is your name?', 'Taylor Otwell')
            ->expectsChoice(
                'Which language do you prefer?',
                'PHP',
                vec['PHP', 'PHP', 'PHP'],
            )
            ->expectsConfirmation('Do you want to continue?', 'no')
            ->assertExitCode(0)
            ->run();
    }

    public function test_console_command_that_fails_if_doesnt_expect_output_but__there_is_interactions(
    ): Awaitable<void> {
        return self::assertFails(
            'Output "+---------------+--------------------+" was printed.',
            $this->artisan('interactions', vec['--no-interaction'])
                ->doesntExpectOutput()
                ->expectsQuestion('What is your name?', 'Taylor Otwell')
                ->expectsChoice(
                    'Which language do you prefer?',
                    'PHP',
                    vec['PHP', 'PHP', 'PHP'],
                )
                ->expectsConfirmation('Do you want to continue?', 'no')
                ->assertExitCode(0),
        );
    }

    public function test_console_command_that_fails_if_doesnt_expect_output_but_outputs_something(
    ): Awaitable<void> {
        return self::assertFails(
            'Output "My name is Taylor Otwell" was printed.',
            $this->artisan('contains')->doesntExpectOutput()->assertExitCode(0),
        );
    }

    public function test_console_command_that_fails_if_doesnt_expect_output_and_does_expect_output(
    ): Awaitable<void> {
        return self::assertFails(
            'Output "My name is Taylor Otwell" was printed.',
            $this->artisan('contains')
                ->doesntExpectOutput()
                ->doesntExpectOutput('My name is Taylor Otwell')
                ->assertExitCode(0),
        );
    }

    public function test_console_command_that_fails_if_the_output_does_not_contain(
    ): Awaitable<void> {
        return self::assertFails(
            'Output does not contain "Otwell Taylor".',
            $this->artisan('contains')
                ->expectsOutputToContain('Otwell Taylor')
                ->assertExitCode(0),
        );
    }

    public async function test_console_command_that_passes_if_one_line_contains_several_expected_substrings(
    ): Awaitable<void> {
        await $this->artisan('contains')
            ->expectsOutput('My name is Taylor Otwell')
            ->expectsOutputToContain('Taylor')
            ->expectsOutputToContain('Otwell')
            ->assertExitCode(0)
            ->run();
    }

    public function test_console_command_that_fails_if_expected_output_contains_an_unexpected_substring(
    ): Awaitable<void> {
        return self::assertFails(
            'Output "Otwell" was printed.',
            $this->artisan('contains')
                ->expectsOutputToContain('Taylor')
                ->doesntExpectOutputToContain('Otwell')
                ->assertExitCode(0),
        );
    }

    public function test_console_command_that_fails_if_outputs_something_unexpected(
    ): Awaitable<void> {
        return self::assertFails(
            'Output "My name is Taylor Otwell" was printed.',
            $this->artisan('contains')
                ->expectsOutput()
                ->doesntExpectOutput('My name is Taylor Otwell')
                ->assertExitCode(0),
        );
    }

    public async function test_console_command_that_passes_if_expected_output_repeats_after_later_output(
    ): Awaitable<void> {
        await $this->artisan('slim')
            ->expectsQuestion('Who?', 'Taylor')
            ->expectsQuestion('What?', 'Otwell')
            ->expectsQuestion('Huh?', 'Taylor')
            ->expectsOutput('Taylor')
            ->expectsOutput('Otwell')
            ->assertExitCode(0)
            ->run();
    }

    public async function test_console_command_that_passes_with_expected_table(
    ): Awaitable<void> {
        await $this->artisan('interactions', vec['--no-interaction'])
            ->expectsQuestion('What is your name?', 'Taylor Otwell')
            ->expectsChoice(
                'Which language do you prefer?',
                'PHP',
                vec['PHP', 'PHP', 'PHP'],
            )
            ->expectsTable(
                vec['Name', 'Email'],
                vec[vec['Taylor Otwell', 'taylor@laravel.com']],
            )
            ->expectsConfirmation('Do you want to continue?', 'yes')
            ->assertExitCode(0)
            ->run();
    }

    public function test_console_command_that_fails_with_different_table(
    ): Awaitable<void> {
        return self::assertFails(
            'Output "| Taylor Otwell | taylor@laravel.org |" was not printed.',
            $this->artisan('interactions', vec['--no-interaction'])
                ->expectsQuestion('What is your name?', 'Taylor Otwell')
                ->expectsChoice(
                    'Which language do you prefer?',
                    'PHP',
                    vec['PHP', 'PHP', 'PHP'],
                )
                ->expectsTable(
                    vec['Name', 'Email'],
                    vec[vec['Taylor Otwell', 'taylor@laravel.org']],
                )
                ->expectsConfirmation('Do you want to continue?', 'yes')
                ->assertExitCode(0),
        );
    }

    public function test_console_command_that_fails_with_different_choices(
    ): Awaitable<void> {
        return self::assertFails(
            'Question "Which language do you prefer?" has different options.',
            $this->artisan('survey')
                ->expectsQuestion('What is your name?', 'Taylor Otwell')
                ->expectsChoice(
                    'Which language do you prefer?',
                    'PHP',
                    vec['PHP', 'Ruby', 'Go'],
                ),
        );
    }

    public async function test_console_command_expectations_do_not_leak_into_nested_commands(
    ): Awaitable<void> {
        await $this->artisan('outer')
            ->expectsOutput('Outer')
            ->expectsOutput('Done')
            ->assertExitCode(0)
            ->run();
    }

    public async function test_console_command_output_expectation_does_not_carry_over_to_the_next_command(
    ): Awaitable<void> {
        await $this->artisan('exit', vec['0'])
            ->doesntExpectOutput()
            ->assertExitCode(0)
            ->run();
        await $this->artisan('contains')
            ->expectsOutput('My name is Taylor Otwell')
            ->assertExitCode(0)
            ->run();
    }

    public async function test_pending_command_can_be_tapped(
    ): Awaitable<void> {
        $newEngland = vec[
            'Connecticut',
            'Maine',
            'Massachusetts',
            'New Hampshire',
            'Rhode Island',
            'Vermont',
        ];
        await $this->artisan('new-england')
            ->expectsOutput(
                'The region of New England consists of the following states:',
            )
            ->tap($command ==> {
                foreach ($newEngland as $state)
                    $command->expectsOutput($state);
            })
            ->assertExitCode(0)
            ->run();
    }

    public async function test_real_console_command_returns_code_with_enabled_mocking(
    ): Awaitable<void> {
        Assert::assertSame(0, await $this->realArtisan('exit', vec['0']));
    }

    public async function test_mock_console_command_returns_pending_command(
    ): Awaitable<void> {
        await $this->mockArtisan('exit', vec['0'])->assertOk()->run();
    }
}

<<__EntryPoint>>
async function laravel_integration_testing_artisan_command_test(
): Awaitable<void> {
    await (new ArtisanCommandTest())->run();
}
