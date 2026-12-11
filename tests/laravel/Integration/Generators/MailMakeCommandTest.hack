namespace Hacklar\Test\Laravel\Integration\Generators;

/**
 * Port of laravel/framework tests/Integration/Generators/MailMakeCommandTest.php.
 *
 * content() renders the named view through the view factory, so the
 * stub names the view as a string where Laravel writes view: 'name'.
 * Views are XHP classes written by make:view.
 * Left out: the --markdown cases, as Markdown mail components are not
 * ported, and the prompts for a missing name and view kind, as the
 * console kernel has no scripted question answers here.
 *
 * Left out by name:
 * - The --markdown cases (Markdown mail components are not ported):
 *   testItCanGenerateMailFileWithMarkdownOption,
 *   testErrorsWillBeDisplayedWhenMarkdownsAlreadyExist.
 * - Prompts for a missing name and view kind (no scripted question answers
 *   here): testItCanGenerateMailWithNoInitialInput,
 *   testItCanGenerateMailWithViewWithNoInitialInput,
 *   testItCanGenerateMailWithMarkdownViewWithNoInitialInput.
 */
final class MailMakeCommandTest extends TestCase {
    public async function testItCanGenerateMailFile(): Awaitable<void> {
        self::assertSame(0, await $this->artisan('make:mail', vec['FooMail']));

        $this->assertFileContains(
            vec[
                'namespace App\Mail;',
                'use type Illuminate\Mail\Mailable;',
                'final class FooMail extends Mailable',
            ],
            'app/Mail/FooMail.hack',
        );
        $this->assertFilenameNotExists('resources/views/foo-mail.hack');
        $this->assertFilenameNotExists('tests/Feature/Mail/FooMailTest.hack');
    }

    public async function testItCanGenerateMailFileWithViewOption(
    ): Awaitable<void> {
        self::assertSame(
            0,
            await $this->artisan(
                'make:mail',
                vec['FooMail', '--view=foo-mail'],
            ),
        );

        $this->assertFileContains(
            vec[
                'namespace App\Mail;',
                'final class FooMail extends Mailable',
                'return new Content(',
                "->make('foo-mail', \$data)",
            ],
            'app/Mail/FooMail.hack',
        );
        $this->assertFilenameExists('resources/views/foo-mail.hack');
    }

    public async function testErrorsWillBeDisplayedWhenViewsAlreadyExist(
    ): Awaitable<void> {
        $existing = 'resources/views/existing-template.hack';
        $this->files
            ->ensureDirectoryExists($this->app()->basePath('resources/views'));
        $this->files->put(
            $this->app()->basePath($existing),
            '<div>My existing template</div>',
        );

        self::assertSame(
            0,
            await $this->artisan(
                'make:mail',
                vec['FooMail', '--view=existing-template'],
            ),
        );

        self::assertStringContainsString('already exists.', $this->output());
        $this->assertFileContains(
            vec[
                'final class FooMail extends Mailable',
                "->make('existing-template', \$data)",
            ],
            'app/Mail/FooMail.hack',
        );
        $this->assertFileContains(
            vec['<div>My existing template</div>'],
            $existing,
        );
    }

    public async function testItCanGenerateMailFileWithTest(): Awaitable<void> {
        self::assertSame(
            0,
            await $this->artisan('make:mail', vec['FooMail', '--test']),
        );

        $this->assertFilenameExists('app/Mail/FooMail.hack');
        $this->assertFilenameNotExists('resources/views/foo-mail.hack');
        $this->assertFilenameExists('tests/Feature/Mail/FooMailTest.hack');
    }
}

<<__EntryPoint>>
async function laravel_integration_generators_mail_make_command_test(
): Awaitable<void> {
    await (new MailMakeCommandTest())->run();
}
