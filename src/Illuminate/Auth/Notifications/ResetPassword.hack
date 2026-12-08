namespace Illuminate\Auth\Notifications;

use namespace HH\Lib\Str;
use type HackCompat\Notifications\NotifiableEntity;
use type Illuminate\Container\Container;
use type Illuminate\Contracts\Auth\CanResetPassword;
use type Illuminate\Contracts\Config\Repository as Config;
use type Illuminate\Contracts\Translation\Translator;
use type Illuminate\Notifications\Messages\MailMessage;

/**
 * Laravel's ResetPassword notification. Lang::get(), config() and
 * route() resolve the translator, the config repository and the
 * application from the container; without a translator the line is
 * used as written with its :placeholders replaced, and without config the
 * link expires in 60 minutes. The reset link is absolute, as Laravel's
 * url(route(..., false)) makes it.
 */
/* HAKANA_IGNORE[MissingFinalOrAbstract] Applications extend Laravel's notification. */
class ResetPassword extends \Illuminate\Notifications\Notification {
    // The callback that should be used to create the reset password URL.
    public static ?(function(NotifiableEntity, string): string)
        $createUrlCallback = null;

    // The callback that should be used to build the mail message.
    public static ?(function(NotifiableEntity, string): mixed) $toMailCallback =
        null;

    public function __construct(public string $token) {}

    <<__Override>>
    public function via(NotifiableEntity $_notifiable): vec<string> {
        return vec['mail'];
    }

    <<__Override>>
    public function toMail(NotifiableEntity $notifiable): mixed {
        $callback = static::$toMailCallback;
        if ($callback is nonnull) return $callback($notifiable, $this->token);
        return $this->buildMailMessage($this->resetUrl($notifiable));
    }

    // The reset password notification mail message for the given URL.
    protected function buildMailMessage(string $url): MailMessage {
        return (new MailMessage())
            ->subject(self::lang('Reset your password'))
            ->line(self::lang(
                'You are receiving this email because we received a password reset request for your account.',
            ))
            ->action(self::lang('Reset Password'), $url)
            ->line(self::lang(
                'This password reset link will expire in :count minutes.',
                dict['count' => self::expire()],
            ))
            ->line(self::lang(
                'If you did not request a password reset, no further action is required.',
            ));
    }

    // The reset URL for the given notifiable.
    protected function resetUrl(NotifiableEntity $notifiable): string {
        $callback = static::$createUrlCallback;
        if ($callback is nonnull) return $callback($notifiable, $this->token);
        return Container::getInstance()
            ->get<\Illuminate\Foundation\Application>()
            ->route('password.reset', dict[
                'token' => $this->token,
                'email' => $notifiable is CanResetPassword
                    ? $notifiable->getEmailForPasswordReset()
                    : '',
            ]);
    }

    // Set a callback that should be used when creating the reset password
    // button URL.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public static function createUrlUsing(
        ?(function(NotifiableEntity, string): string) $callback,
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

    private static function expire(): string {
        $container = Container::getInstance();
        if (!$container->bound<Config>()) return '60';
        $config = $container->get<Config>();
        $broker = $config->get('auth.defaults.passwords');
        $expire = $config->get(
            'auth.passwords.'.($broker is string ? $broker : '').'.expire',
        );
        return $expire is arraykey ? (string)$expire : '';
    }

    private static function lang(
        string $key,
        dict<string, string> $replace = dict[],
    ): string {
        $container = Container::getInstance();
        if ($container->bound<Translator>()) {
            $line = $container->get<Translator>()->get($key, $replace);
            if ($line is string) return $line;
        }
        foreach ($replace as $name => $value)
            $key = Str\replace($key, ':'.$name, $value);
        return $key;
    }
}
