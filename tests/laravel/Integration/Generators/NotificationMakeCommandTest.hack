namespace Hacklar\Test\Laravel\Integration\Generators;

/**
 * Port of laravel/framework tests/Integration/Generators/NotificationMakeCommandTest.php.
 *
 * Hack differences:
 * - The notification and its test are .hack files, and the stub imports
 *   its classes with use type.
 * - MailMessage::markdown() names a view in the view factory, and the
 *   markdown view is an XHP class written by make:view, so the view files
 *   are resources/views/<name>.hack and are checked for existence where
 *   upstream checks for Blade's <x-mail::message>.
 * - --markdown= (an empty value) stands in for --markdown without a
 *   value.
 * - The prompt tests run through a PendingCommand (pendingArtisan()), as
 *   the kernel's call() answers no questions.
 */
final class NotificationMakeCommandTest extends TestCase {
    public async function testItCanGenerateNotificationFile(): Awaitable<void> {
        self::assertSame(
            0,
            await $this->artisan('make:notification', vec['FooNotification']),
        );

        $this->assertFileContains(
            vec[
                'namespace App\Notifications;',
                'use type Illuminate\Notifications\Notification;',
                'final class FooNotification extends Notification',
                'return (new MailMessage())',
            ],
            'app/Notifications/FooNotification.hack',
        );

        $this->assertFilenameNotExists('resources/views/foo-notification.hack');
        $this->assertFilenameNotExists(
            'tests/Feature/Notifications/FooNotificationTest.hack',
        );
    }

    public async function testItCanGenerateNotificationFileWithMarkdownOption(
    ): Awaitable<void> {
        self::assertSame(
            0,
            await $this->artisan(
                'make:notification',
                vec['FooNotification', '--markdown=foo-notification'],
            ),
        );

        $this->assertFileContains(
            vec[
                'namespace App\Notifications;',
                'final class FooNotification extends Notification',
                "return (new MailMessage())->markdown('foo-notification')",
            ],
            'app/Notifications/FooNotification.hack',
        );

        $this->assertFilenameExists('resources/views/foo-notification.hack');
    }

    public async function testItCanGenerateNotificationFileWithMarkdownOptionWithoutValue(
    ): Awaitable<void> {
        self::assertSame(
            0,
            await $this->artisan(
                'make:notification',
                vec['FooNotification', '--markdown='],
            ),
        );

        $this->assertFileContains(
            vec[
                'namespace App\Notifications;',
                'final class FooNotification extends Notification',
                "return (new MailMessage())->markdown('mail.foo-notification')",
            ],
            'app/Notifications/FooNotification.hack',
        );

        $this->assertFilenameExists(
            'resources/views/mail/foo-notification.hack',
        );
    }

    public async function testItCanGenerateNotificationFileWithTest(
    ): Awaitable<void> {
        self::assertSame(
            0,
            await $this->artisan(
                'make:notification',
                vec['FooNotification', '--test'],
            ),
        );

        $this->assertFilenameExists('app/Notifications/FooNotification.hack');
        $this->assertFilenameNotExists('resources/views/foo-notification.hack');
        $this->assertFilenameExists(
            'tests/Feature/Notifications/FooNotificationTest.hack',
        );
    }

    public async function testItCanGenerateNotificationFileWithNotInitialInput(
    ): Awaitable<void> {
        await $this->pendingArtisan('make:notification')
            ->expectsQuestion(
                'What should the notification be named?',
                'FooNotification',
            )
            ->expectsQuestion(
                'Would you like to create a markdown view?',
                false,
            )
            ->assertExitCode(0)
            ->run();

        $this->assertFilenameExists('app/Notifications/FooNotification.hack');
        $this->assertFilenameNotExists('resources/views/foo-notification.hack');
    }

    public async function testItCanGenerateNotificationFileWithMarkdownTemplateWithNotInitialInput(
    ): Awaitable<void> {
        await $this->pendingArtisan('make:notification')
            ->expectsQuestion(
                'What should the notification be named?',
                'FooNotification',
            )
            ->expectsQuestion('Would you like to create a markdown view?', true)
            ->expectsQuestion(
                'What should the markdown view be named?',
                'foo-notification',
            )
            ->assertExitCode(0)
            ->run();

        $this->assertFilenameExists('app/Notifications/FooNotification.hack');
        $this->assertFilenameExists('resources/views/foo-notification.hack');
    }
}

<<__EntryPoint>>
async function laravel_integration_generators_notification_make_command_test(
): Awaitable<void> {
    await (new NotificationMakeCommandTest())->run();
}
