namespace Illuminate\Console\View\Components;

use namespace HH\Lib\{C, Regex, Str, Vec};
use type Illuminate\Console\OutputStyle;

/**
 * The base of Laravel's console view components.
 *
 * Laravel compiles a PHP view per component and renders its HTML with
 * Termwind. Each component here builds its lines directly: renderView()
 * takes the rendered text, turns the Symfony style tags the mutators add
 * (<options=bold>, <fg=gray> and the like) into ANSI sequences when the
 * output is a decorated terminal, strips them otherwise, and writes the
 * text with the given verbosity. Mutators are passed as callbacks rather
 * than class names, since Hack does not construct classes by name, and
 * each mutator's __invoke is its apply() method, since Hack objects are
 * not callable.
 * usingQuestionHelper() is not ported: questions go through OutputStyle's
 * prompts, which have no Symfony question helper to swap.
 */
abstract class Component {
    const dict<string, int> COLORS = dict[
        'black' => 30,
        'red' => 31,
        'green' => 32,
        'yellow' => 33,
        'blue' => 34,
        'magenta' => 35,
        'cyan' => 36,
        'white' => 37,
        'gray' => 90,
        'default' => 39,
    ];
    const dict<string, int> OPTIONS = dict[
        'bold' => 1,
        'underscore' => 4,
        'blink' => 5,
        'reverse' => 7,
        'conceal' => 8,
    ];

    public function __construct(protected OutputStyle $output) {}

    // Writes the rendered view, formatting its style tags for the output.
    protected function renderView(
        string $rendered,
        int $verbosity,
    ): Awaitable<void> {
        return $this->output->writeln($this->format($rendered), $verbosity);
    }

    // Symfony's formatter for the subset of tags the components use: each
    // <fg=..;bg=..;options=..> opens a style and </> resets it. Undecorated
    // output drops the tags.
    protected function format(string $text): string {
        return self::formatFor($this->output, $text);
    }

    // Hack-only: format() for any output, so commands that write lines
    // with style tags directly, as Symfony's writeln() formats them, get
    // the same treatment.
    public static function formatFor(
        OutputStyle $output,
        string $text,
    ): string {
        $decorated = $output->isDecorated();
        $text = Regex\replace_with(
            $text,
            re'/<((?:fg|bg|options)=[^>]+)>/',
            $match ==> $decorated ? self::sequence($match[1]) : '',
        );
        return Str\replace($text, '</>', $decorated ? "\e[0m" : '');
    }

    // Wraps the text in a style, as a Termwind class list would.
    protected function style(string $text, string $style): string {
        return '<'.$style.'>'.$text.'</>';
    }

    private static function sequence(string $style): string {
        $codes = vec[];
        foreach (Str\split($style, ';') as $part) {
            $pair = Str\split($part, '=', 2);
            $value = $pair[1] ?? '';
            switch ($pair[0]) {
                case 'fg':
                    $codes[] = (string)(self::COLORS[$value] ?? 39);
                    break;
                case 'bg':
                    $codes[] = (string)((self::COLORS[$value] ?? 39) + 10);
                    break;
                case 'options':
                    foreach (Str\split($value, ',') as $option) {
                        $code = self::OPTIONS[$option] ?? null;
                        if ($code is nonnull) $codes[] = (string)$code;
                    }
                    break;
                default:
                    break;
            }
        }
        return C\is_empty($codes) ? '' : "\e[".Str\join($codes, ';').'m';
    }

    // The text's display width without style tags or ANSI sequences.
    protected static function displayWidth(string $text): int {
        $plain = Regex\replace(
            $text,
            re'/<[\w=#\/\;,:.&,%?]+>|\e\[\d+(?:;\d+)*m/',
            '',
        );
        return (int)\mb_strlen($plain);
    }

    // Termwind's terminal width: COLUMNS when set, otherwise 80.
    protected static function terminalWidth(): int {
        $columns = \getenv('COLUMNS');
        if ($columns is string && \ctype_digit($columns) && (int)$columns > 0)
            return (int)$columns;
        return 80;
    }

    // Applies each mutator to the string in turn.
    protected function mutate(
        string $data,
        vec<(function(string): string)> $mutators,
    ): string {
        foreach ($mutators as $mutator)
            $data = $mutator($data);
        return $data;
    }

    // Applies each mutator to every string in the list.
    protected function mutateEach(
        vec<string> $data,
        vec<(function(string): string)> $mutators,
    ): vec<string> {
        return Vec\map($data, $item ==> $this->mutate($item, $mutators));
    }
}
