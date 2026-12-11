namespace Illuminate\Console\View\Components;

use type Illuminate\Console\OutputStyle;

/**
 * Laravel's console components factory. Laravel resolves each component
 * by name through __call; the components are explicit methods here.
 */
final class Factory {
    public function __construct(protected OutputStyle $output) {}

    /* HAKANA_IGNORE[UnusedOptionalParameter] Laravel API. */
    public function alert(string $string, int $verbosity = 0): Awaitable<void> {
        return (new Alert($this->output))->render($string, $verbosity);
    }

    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function ask(
        string $question,
        ?string $default = null,
        bool $multiline = false,
    ): Awaitable<string> {
        return
            (new Ask($this->output))->render($question, $default, $multiline);
    }

    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function askWithCompletion(
        string $question,
        vec<string> $choices,
        ?string $default = null,
    ): Awaitable<string> {
        return (new AskWithCompletion($this->output))
            ->render($question, $choices, $default);
    }

    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function bulletList(
        vec<string> $elements,
        int $verbosity = 0,
    ): Awaitable<void> {
        return (new BulletList($this->output))->render($elements, $verbosity);
    }

    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function choice(
        string $question,
        vec<string> $choices,
        ?string $default = null,
    ): Awaitable<string> {
        return (new Choice($this->output))
            ->render($question, $choices, $default);
    }

    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function confirm(
        string $question,
        bool $default = false,
    ): Awaitable<bool> {
        return (new Confirm($this->output))->render($question, $default);
    }

    /* HAKANA_IGNORE[UnusedOptionalParameter] Laravel API. */
    public function info(string $string, int $verbosity = 0): Awaitable<void> {
        return (new Info($this->output))->render($string, $verbosity);
    }

    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function success(
        string $string,
        int $verbosity = 0,
    ): Awaitable<void> {
        return (new Success($this->output))->render($string, $verbosity);
    }

    /* HAKANA_IGNORE[UnusedOptionalParameter] Laravel API. */
    public function error(string $string, int $verbosity = 0): Awaitable<void> {
        return (new Error($this->output))->render($string, $verbosity);
    }

    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function line(
        string $style,
        string $string,
        int $verbosity = 0,
    ): Awaitable<void> {
        return (new Line($this->output))->render($style, $string, $verbosity);
    }

    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function secret(string $question): Awaitable<string> {
        return (new Secret($this->output))->render($question);
    }

    /* HAKANA_IGNORE[UnusedOptionalParameter] Laravel API. */
    public function task(
        string $description,
        ?(function(): Awaitable<mixed>) $task = null,
        int $verbosity = 0,
    ): Awaitable<void> {
        return (new Task($this->output))
            ->render($description, $task, $verbosity);
    }

    /* HAKANA_IGNORE[UnusedOptionalParameter] Laravel API. */
    public function twoColumnDetail(
        string $first,
        ?string $second = null,
        int $verbosity = 0,
    ): Awaitable<void> {
        return (new TwoColumnDetail($this->output))
            ->render($first, $second, $verbosity);
    }

    /* HAKANA_IGNORE[UnusedOptionalParameter] Laravel API. */
    public function warn(string $string, int $verbosity = 0): Awaitable<void> {
        return (new Warn($this->output))->render($string, $verbosity);
    }
}
