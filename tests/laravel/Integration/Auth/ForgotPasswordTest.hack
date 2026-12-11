namespace Hacklar\Test\Laravel\Integration\Auth;

use type Illuminate\Auth\Notifications\ResetPassword;
use type Illuminate\Notifications\Messages\MailMessage;
use type Illuminate\Routing\Router;
use type Illuminate\Support\Facades\Notification;

/**
 * Port of laravel/framework tests/Integration/Auth/ForgotPasswordTest.php.
 *
 * See ForgotPasswordTestCase for the application and broker. Event::fake()
 * becomes the broker's typed dispatcher recording PasswordResetLinkSent,
 * and the user is the provider's in-memory user rather than a factory row.
 * The closures given to createUrlUsing() and toMailUsing() take the
 * notifiable and token as Laravel's do; __() is left out of the custom
 * mail message, as no translator is bound.
 */
final class ForgotPasswordTest extends ForgotPasswordTestCase {
    <<__Override>>
    protected function defineRoutes(Router $router): void {
        $router->get('password/reset/{token}', async $_ ==> self::ok())
            ->name('password.reset');
        $router->get('custom/password/reset/{token}', async $_ ==> self::ok())
            ->name('custom.password.reset');
    }

    public async function testItCanSendForgotPasswordEmail(): Awaitable<void> {
        Notification::fake();
        $user = $this->user();

        await $this->broker()->sendResetLink(dict['email' => $user->email]);

        Notification::assertSentTo(
            $user,
            ResetPassword::class,
            ($notification, $_channels) ==> {
                $notification = $notification as ResetPassword;
                $message = $notification->toMail($user) as MailMessage;

                return $notification->token !== '' &&
                    $message->actionUrl ===
                        self::route('password.reset', dict[
                            'token' => $notification->token,
                            'email' => $user->email,
                        ]);
            },
        );
    }

    public async function testItCanTriggerPasswordResetSentEvent(
    ): Awaitable<void> {
        Notification::fake();
        $user = $this->user();

        await $this->broker()->sendResetLink(dict['email' => $user->email]);

        self::assertCount(1, $this->events);
        self::assertEquals(1, $this->events[0]->user->id);
    }

    public async function testItCanSendForgotPasswordEmailViaCreateUrlUsing(
    ): Awaitable<void> {
        Notification::fake();

        ResetPassword::createUrlUsing(
            ($_user, string $token) ==>
                self::route('custom.password.reset', dict['token' => $token]),
        );

        $user = $this->user();

        await $this->broker()->sendResetLink(dict['email' => $user->email]);

        Notification::assertSentTo(
            $user,
            ResetPassword::class,
            ($notification, $_channels) ==> {
                $notification = $notification as ResetPassword;
                $message = $notification->toMail($user) as MailMessage;

                return $notification->token !== '' &&
                    $message->actionUrl ===
                        self::route('custom.password.reset', dict[
                            'token' => $notification->token,
                        ]);
            },
        );
    }

    public async function testItCanSendForgotPasswordEmailViaToMailUsing(
    ): Awaitable<void> {
        Notification::fake();

        ResetPassword::toMailUsing(
            ($_notifiable, $token) ==> (new MailMessage())
                ->subject('Reset your password')
                ->line(
                    'You are receiving this email because we received a password reset request for your account.',
                )
                ->action(
                    'Reset Password',
                    self::route(
                        'custom.password.reset',
                        dict['token' => $token],
                    ),
                )
                ->line(
                    'If you did not request a password reset, no further action is required.',
                ),
        );

        $user = $this->user();

        await $this->broker()->sendResetLink(dict['email' => $user->email]);

        Notification::assertSentTo(
            $user,
            ResetPassword::class,
            ($notification, $_channels) ==> {
                $notification = $notification as ResetPassword;
                $message = $notification->toMail($user) as MailMessage;

                return $notification->token !== '' &&
                    $message->actionUrl ===
                        self::route('custom.password.reset', dict[
                            'token' => $notification->token,
                        ]);
            },
        );
    }
}

<<__EntryPoint>>
async function laravel_integration_auth_forgot_password_test(
): Awaitable<void> {
    await (new ForgotPasswordTest())->run();
}
