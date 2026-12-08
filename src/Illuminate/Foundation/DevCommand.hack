namespace Illuminate\Foundation;

use namespace HH\Lib\Str;

// The stack frame that registered a dev command, as debug_backtrace()
// reports it.
type DevCommandSource = dict<string, mixed>;

type DevCommandArray = shape(
    'command' => string,
    'name' => string,
    'color' => ?string,
    'source' => DevCommandSource,
    'priority' => int,
);

/**
 * One process `artisan dev` runs, as Laravel's DevCommand describes it.
 */
/* HAKANA_IGNORE[MissingFinalOrAbstract] Laravel's command is extensible. */
class DevCommand {
    const int PRIORITY_DEFAULT = 0;
    const int PRIORITY_VENDOR = 1;
    const int PRIORITY_USERLAND = 2;

    protected ?string $color = null;
    protected string $name;

    public function __construct(
        protected string $command,
        protected DevCommandSource $source,
        ?string $name = null,
        protected int $priority = self::PRIORITY_USERLAND,
    ) {
        $this->name = $name ?? self::nameFromCommand($command);
    }

    // Derive a name from the first word of the command.
    public static function nameFromCommand(string $command): string {
        $space = Str\search($command, ' ');
        return $space is null || $space === 0
            ? $command
            : Str\slice($command, 0, $space);
    }

    public function name(): string {
        return $this->name;
    }

    public function priority(): int {
        return $this->priority;
    }

    // Set the color for the command.
    public function color(string $color): this {
        $this->color = $color;
        return $this;
    }

    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function blue(): this {
        return $this->color(DevCommandColor::BLUE);
    }

    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function purple(): this {
        return $this->color(DevCommandColor::PURPLE);
    }

    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function pink(): this {
        return $this->color(DevCommandColor::PINK);
    }

    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function orange(): this {
        return $this->color(DevCommandColor::ORANGE);
    }

    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function green(): this {
        return $this->color(DevCommandColor::GREEN);
    }

    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function yellow(): this {
        return $this->color(DevCommandColor::YELLOW);
    }

    // Get the array representation of the command.
    public function toArray(): DevCommandArray {
        return shape(
            'command' => $this->command,
            'name' => $this->name,
            'color' => $this->color,
            'source' => $this->source,
            'priority' => $this->priority,
        );
    }
}
