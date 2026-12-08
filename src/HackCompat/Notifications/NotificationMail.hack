namespace HackCompat\Notifications;

use namespace HH\Lib\{Str, Vec};
use type Facebook\XHP\HTML\{a, br, div, h1, p, span};
use type Illuminate\Contracts\Support\Htmlable;

/**
 * Laravel's notifications::email layout without Markdown: the greeting
 * (or "Whoops!" / "Hello!"), the intro lines, the action button, the outro
 * lines, the salutation (or "Regards," and APP_NAME) and the subcopy with
 * the action URL. html() renders it as XHP; text() as plain lines. A
 * MailMessage that names another template with markdown() renders that
 * view from the container's view factory instead.
 */
abstract final class NotificationMail {
    const string DEFAULT_TEMPLATE = 'notifications::email';

    public static async function html(
        ?string $template,
        dict<string, mixed> $data,
    ): Awaitable<string> {
        if ($template is nonnull && $template !== self::DEFAULT_TEMPLATE) {
            return await \Illuminate\Container\Container::getInstance()
                ->get<\Illuminate\Contracts\View\Factory>()
                ->make($template, $data)
                ->render();
        }
        $level = $data['level'] ?? 'info';
        $actionText = $data['actionText'] ?? null;
        $actionUrl = (string)($data['actionUrl'] ?? '');
        $body = <div class="notification" />;
        $body->appendChild(<h1>{self::greeting($data)}</h1>);
        foreach (self::lines($data['introLines'] ?? null) as $line)
            $body->appendChild(<p>{self::child($line)}</p>);
        if ($actionText is string) {
            $color =
                $level === 'success' || $level === 'error' ? $level : 'primary';
            $body->appendChild(
                <p class="action">
                    <a
                        href={$actionUrl}
                        class={'button button-'.(string)$color}>
                        {$actionText}
                    </a>
                </p>,
            );
        }
        foreach (self::lines($data['outroLines'] ?? null) as $line)
            $body->appendChild(<p>{self::child($line)}</p>);
        $salutation = $data['salutation'] ?? null;
        $body->appendChild(
            $salutation is string && $salutation !== ''
                ? <p>{$salutation}</p>
                : <p>Regards,<br />{self::appName()}</p>,
        );
        if ($actionText is string)
            $body->appendChild(
                <p class="subcopy">
                    {
                        'If you\'re having trouble clicking the "'.
                        $actionText.
                        '" button, copy and paste the URL below into your web browser: '
                    }
                    <span class="break-all">
                        {(string)($data['displayableActionUrl'] ?? $actionUrl)}
                    </span>
                </p>,
            );
        return await $body->toStringAsync();
    }

    public static function text(dict<string, mixed> $data): string {
        $out = vec[self::greeting($data)];
        foreach (self::lines($data['introLines'] ?? null) as $line)
            $out[] = $line is Htmlable ? \strip_tags($line->toHtml()) : $line;
        $actionText = $data['actionText'] ?? null;
        if ($actionText is string)
            $out[] = $actionText.': '.(string)($data['actionUrl'] ?? '');
        foreach (self::lines($data['outroLines'] ?? null) as $line)
            $out[] = $line is Htmlable ? \strip_tags($line->toHtml()) : $line;
        $salutation = $data['salutation'] ?? null;
        $out[] = $salutation is string && $salutation !== ''
            ? $salutation
            : "Regards,\n".self::appName();
        return Str\join($out, "\n\n");
    }

    private static function greeting(dict<string, mixed> $data): string {
        $greeting = $data['greeting'] ?? null;
        if ($greeting is string && $greeting !== '') return $greeting;
        return ($data['level'] ?? null) === 'error' ? 'Whoops!' : 'Hello!';
    }

    private static function lines(
        mixed $lines,
    ): vec<\Illuminate\Notifications\Messages\FormattedLine> {
        if (!($lines is vec<_>)) return vec[];
        return Vec\map(
            $lines,
            $line ==> $line is Htmlable ? $line : (string)($line as arraykey),
        );
    }

    private static function child(
        \Illuminate\Notifications\Messages\FormattedLine $line,
    ): \XHPChild {
        return $line is Htmlable ? new TrustedHtml($line) : $line;
    }

    private static function appName(): string {
        return \Illuminate\Support\Env::get('APP_NAME', 'Laravel');
    }
}
