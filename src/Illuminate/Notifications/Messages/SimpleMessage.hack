namespace Illuminate\Notifications\Messages;

use namespace HH\Lib\{Regex, Str, Vec};
use type Illuminate\Contracts\Support\Htmlable;
use type Illuminate\Notifications\Action;

// One line of a message: text, trusted HTML, or words joined with spaces.
case type MessageLine = string | Htmlable | vec<string> | Action;

// A line as the message stores it.
case type FormattedLine = string | Htmlable;

/* HAKANA_IGNORE[MissingFinalOrAbstract] MailMessage extends it. */
class SimpleMessage {
    // The "level" of the notification (info, success, error).
    public string $level = 'info';

    // The subject of the notification.
    public ?string $subject = null;

    // The notification's greeting.
    public ?string $greeting = null;

    // The notification's salutation.
    public ?string $salutation = null;

    // The "intro" lines of the notification.
    public vec<FormattedLine> $introLines = vec[];

    // The "outro" lines of the notification.
    public vec<FormattedLine> $outroLines = vec[];

    // The text / label for the action.
    public ?string $actionText = null;

    // The action URL.
    public ?string $actionUrl = null;

    // The name of the mailer that should send the notification.
    public ?string $mailer = null;

    // Indicate that the notification gives information about a successful operation.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function success(): this {
        $this->level = 'success';
        return $this;
    }

    // Indicate that the notification gives information about an error.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function error(): this {
        $this->level = 'error';
        return $this;
    }

    // Set the "level" of the notification (success, error, etc.).
    /* HAKANA_IGNORE[UnusedReturnValue] Laravel API. */
    public function level(string $level): this {
        $this->level = $level;
        return $this;
    }

    // Set the subject of the notification.
    public function subject(string $subject): this {
        $this->subject = $subject;
        return $this;
    }

    // Set the greeting of the notification.
    public function greeting(string $greeting): this {
        $this->greeting = $greeting;
        return $this;
    }

    // Set the salutation of the notification.
    public function salutation(string $salutation): this {
        $this->salutation = $salutation;
        return $this;
    }

    // Add a line of text to the notification.
    public function line(?MessageLine $line): this {
        return $this->with($line);
    }

    // Add a line of text to the notification if the given condition is true.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function lineIf(bool $boolean, ?MessageLine $line): this {
        if ($boolean) return $this->line($line);
        return $this;
    }

    // Add lines of text to the notification.
    public function lines(vec<MessageLine> $lines): this {
        foreach ($lines as $line)
            $this->line($line);
        return $this;
    }

    // Add lines of text to the notification if the given condition is true.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function linesIf(bool $boolean, vec<MessageLine> $lines): this {
        if ($boolean) return $this->lines($lines);
        return $this;
    }

    // Add a line of text to the notification.
    public function with(?MessageLine $line): this {
        if ($line is Action) {
            $this->action($line->text, $line->url);
        } else if ($this->actionText is null || $this->actionText === '') {
            $this->introLines[] = $this->formatLine($line);
        } else {
            $this->outroLines[] = $this->formatLine($line);
        }
        return $this;
    }

    // Format the given line of text.
    protected function formatLine(?MessageLine $line): FormattedLine {
        if ($line is Htmlable) return $line;
        if ($line is Action) return $line->text;
        if ($line is vec<_>)
            return Str\join(Vec\map($line, $part ==> Str\trim($part)), ' ');
        return Str\trim(Str\join(
            Vec\map(
                Regex\split($line ?? '', re'/\r\n|\r|\n/'),
                $part ==> Str\trim($part),
            ),
            ' ',
        ));
    }

    // Configure the "call to action" button.
    /* HAKANA_IGNORE[UnusedReturnValue] Laravel API. */
    public function action(string $text, string $url): this {
        $this->actionText = $text;
        $this->actionUrl = $url;
        return $this;
    }

    // Set the name of the mailer that should send the notification.
    public function mailer(string $mailer): this {
        $this->mailer = $mailer;
        return $this;
    }

    // Get an array representation of the message.
    public function toArray(): dict<string, mixed> {
        return dict[
            'level' => $this->level,
            'subject' => $this->subject,
            'greeting' => $this->greeting,
            'salutation' => $this->salutation,
            'introLines' => $this->introLines,
            'outroLines' => $this->outroLines,
            'actionText' => $this->actionText,
            'actionUrl' => $this->actionUrl,
            'displayableActionUrl' => Str\replace_every(
                $this->actionUrl ?? '',
                dict['mailto:' => '', 'tel:' => ''],
            ),
        ];
    }
}
