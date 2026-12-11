namespace Hacklar\Test\Laravel\Integration\Auth;

use type Illuminate\Auth\Notifications\ResetPassword;
use type Illuminate\Notifications\Messages\MailMessage;
use type Illuminate\Routing\Router;
use type Illuminate\Support\Facades\Notification;

/**
 * Port of laravel/framework
 * tests/Integration/Auth/ForgotPasswordWithoutDefaultRoutesTest.php.
 *
 * See ForgotPasswordTestCase for the application and broker; the user is
 * the provider's in-memory user rather than a factory row. Without a
 * password.reset route, building the default reset link in toMail()
 * throws RouteNotFoundException; the notification is still recorded by
 * the fake, so the case asserts the exception from the assertion's
 * filter, as Laravel's does.
 * The closures given to createUrlUsing() and toMailUsing() take the
 * notifiable and token as Laravel's do; __() is left out of the custom
 * mail message, as no translator is bound.
 */
final class ForgotPasswordWithoutDefaultRoutesTest
    extends ForgotPasswordTestCase {
    <<__Override>>
    protected function defineRoutes(Router $router): void {
        $router->get('custom/password/reset/{token}', async $_ ==> self::ok())
            ->name('custom.password.reset');
    }

    public async function testItCannotSendForgotPasswordEmail(
    ): Awaitable<void> {
        Notification::fake();
        $user = $this->user();

        await $this->broker()->sendResetLink(dict['email' => $user->email]);

        self::assertThrows(
            \HackCompat\Routing\RouteNotFoundException::class,
            () ==> Notification::assertSentTo(
                $user,
                ResetPassword::class,
                ($notification, $_channels) ==> {
                    $notification = $notification as ResetPassword;
                    $message = $notification->toMail($user) as MailMessage;

                    return $notification->token !== '' &&
                        $message->actionUrl ===
                            self::route('custom.password.reset', dict[
                                'token' => $notification->token,
                                'email' => $user->email,
                            ]);
                },
            ),
            'Route [password.reset] not defined.',
        );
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
async function laravel_integration_auth_forgot_password_without_default_routes_test(
): Awaitable<void> {
    await (new ForgotPasswordWithoutDefaultRoutesTest())->run();
}
