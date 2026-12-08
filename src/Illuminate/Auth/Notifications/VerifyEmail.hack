namespace Illuminate\Auth\Notifications;

use type HackCompat\Notifications\NotifiableEntity;
use type Illuminate\Container\Container;
use type Illuminate\Contracts\Auth\{Authenticatable, MustVerifyEmail};
use type Illuminate\Contracts\Config\Repository as Config;
use type Illuminate\Contracts\Translation\Translator;
use type Illuminate\Notifications\Messages\MailMessage;

/**
 * Laravel's VerifyEmail notification. Lang::get(), Config::get() and
 * URL::temporarySignedRoute() resolve the translator, the config
 * repository and the application from the container; without a translator
 * the line is used as written. The id parameter is the user's
 * getAuthIdentifier(), where Laravel uses the model's getKey().
 */
/* HAKANA_IGNORE[MissingFinalOrAbstract] Applications extend Laravel's notification. */
class VerifyEmail extends \Illuminate\Notifications\Notification {
    // The callback that should be used to create the verify email URL.
    public static ?(function(NotifiableEntity): string) $createUrlCallback =
        null;

    // The callback that should be used to build the mail message.
    public static ?(function(NotifiableEntity, string): mixed) $toMailCallback =
        null;

    <<__Override>>
    public function via(NotifiableEntity $_notifiable): vec<string> {
        return vec['mail'];
    }

    <<__Override>>
    public function toMail(NotifiableEntity $notifiable): mixed {
        $verificationUrl = $this->verificationUrl($notifiable);
        $callback = static::$toMailCallback;
        if ($callback is nonnull)
            return $callback($notifiable, $verificationUrl);
        return $this->buildMailMessage($verificationUrl);
    }

    // The verify email notification mail message for the given URL.
    protected function buildMailMessage(string $url): MailMessage {
        return (new MailMessage())
            ->subject(self::lang('Verify your email address'))
            ->line(self::lang(
                'Please click the button below to verify your email address.',
            ))
            ->action(self::lang('Verify Email Address'), $url)
            ->line(self::lang(
                'If you did not create an account, no further action is required.',
            ));
    }

    // The verification URL for the given notifiable.
    protected function verificationUrl(NotifiableEntity $notifiable): string {
        $callback = static::$createUrlCallback;
        if ($callback is nonnull) return $callback($notifiable);
        $container = Container::getInstance();
        $minutes = $container->bound<Config>()
            ? $container->get<Config>()->get('auth.verification.expire', 60)
            : 60;
        return $container->get<\Illuminate\Foundation\Application>()
            ->signedRoute(
                'verification.verify',
                dict[
                    'id' => $notifiable is Authenticatable
                        ? $notifiable->getAuthIdentifier()
                        : '',
                    'hash' => (string)\sha1(
                        $notifiable is MustVerifyEmail
                            ? $notifiable->getEmailForVerification()
                            : '',
                    ),
                ],
                \time() + ($minutes is int ? $minutes : 60) * 60,
            );
    }

    // Set a callback that should be used when creating the email
    // verification URL.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public static function createUrlUsing(
        ?(function(NotifiableEntity): string) $callback,
    ): void {
        static::$createUrlCallback = $callback;
    }

    // Set a callback that should be used when building the notification
    // mail message.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public static function toMailUsing(
        ?(function(NotifiableEntity, string): mixed) $callback,
    ): void {
        static::$toMailCallback = $callback;
    }

    private static function lang(string $key): string {
        $container = Container::getInstance();
        if ($container->bound<Translator>()) {
            $line = $container->get<Translator>()->get($key);
            if ($line is string) return $line;
        }
        return $key;
    }
}
