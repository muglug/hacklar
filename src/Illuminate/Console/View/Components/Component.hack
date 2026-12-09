namespace Illuminate\Console\View\Components;

use namespace HH\Lib\{C, Math, Regex, Str, Vec};
use type Illuminate\Console\OutputStyle;

/**
 * The base of Laravel's console view components.
 *
 * Laravel compiles a PHP view per component and renders its HTML with
 * Termwind. Here compile() renders the same four views (alert,
 * bullet-list, line and two-column-detail) as styled text from their data,
 * and renderView() turns the Symfony style tags the views and mutators add
 * (<options=bold>, <fg=gray> and the like) into ANSI sequences when the
 * output is a decorated terminal, strips them otherwise, and writes the
 * text with the given verbosity. Mutators are passed as callbacks rather
 * than class names, since Hack does not construct classes by name, and
 * each mutator's __invoke is its apply() method, since Hack objects are
 * not callable.
 * usingQuestionHelper() runs the question as Laravel does, but has no
 * helper to swap: OutputStyle's prompts already render questions the way
 * Laravel's QuestionHelper does.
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

    // Renders the given view, formatting its style tags for the output.
    protected function renderView(
        string $view,
        dict<string, mixed> $data,
        int $verbosity,
    ): Awaitable<void> {
        return $this->output
            ->writeln($this->format($this->compile($view, $data)), $verbosity);
    }

    // Compile the given view contents: the view's text with style tags.
    // Laravel includes resources/views/components/<view>.php with the data
    // extracted; the views are rendered here by Hack code from the same
    // data keys.
    protected function compile(
        string $view,
        dict<string, mixed> $data,
    ): string {
        switch ($view) {
            case 'alert':
                return self::alertView(self::viewString($data, 'content'));
            case 'bullet-list':
                $elements = $data['elements'] ?? null;
                return $this->bulletListView(
                    $elements is vec<_>
                        ? Vec\map($elements, $element ==> (string)$element)
                        : vec[],
                );
            case 'line':
                return $this->lineView(
                    (int)($data['marginTop'] ?? 0),
                    self::viewString($data, 'bgColor'),
                    self::viewString($data, 'fgColor'),
                    self::viewString($data, 'title'),
                    self::viewString($data, 'content'),
                );
            case 'two-column-detail':
                return $this->twoColumnDetailView(
                    self::viewString($data, 'first'),
                    self::viewString($data, 'second'),
                );
            default:
                throw new \InvalidArgumentException(
                    'View ['.$view.'] not found.',
                );
        }
    }

    // Run the given callable with Laravel's question helper. OutputStyle's
    // prompts already format questions as Laravel's helper does, so the
    // callable runs as it is.
    protected function usingQuestionHelper<T>((function(): T) $callable): T {
        return $callable();
    }

    private static function viewString(
        dict<string, mixed> $data,
        string $key,
    ): string {
        $value = $data[$key] ?? '';
        return $value is string ? $value : (string)($value as arraykey);
    }

    // alert.php: a full-width yellow banner with the uppercased content
    // centred between padding lines.
    private static function alertView(string $content): string {
        $content = self::uppercase($content);
        $width =
            Math\maxva(self::terminalWidth() - 4, self::displayWidth($content));
        $left = Math\int_div($width - self::displayWidth($content), 2);
        $right = $width - self::displayWidth($content) - $left;
        $padding = '<bg=yellow;fg=black>'.Str\repeat(' ', $width).'</>';
        $text = '<bg=yellow;fg=black>'.
            Str\repeat(' ', $left).
            $content.
            Str\repeat(' ', $right).
            '</>';
        return "\n  ".$padding."\n  ".$text."\n  ".$padding;
    }

    // Uppercases the text outside the style tags, as Termwind's uppercase
    // class does.
    private static function uppercase(string $text): string {
        $parts = Regex\split($text, re'/(<[^>]*>)/');
        $tags = Regex\every_match($text, re'/<[^>]*>/');
        $out = '';
        foreach ($parts as $index => $part) {
            $out .= Str\uppercase($part);
            $tag = $tags[$index] ?? null;
            if ($tag is nonnull) $out .= $tag[0];
        }
        return $out;
    }

    // bullet-list.php: each element on its own gray line after a "⇂".
    private function bulletListView(vec<string> $elements): string {
        return Str\join(
            Vec\map(
                $elements,
                $element ==> '  '.$this->style('⇂ '.$element, 'fg=gray'),
            ),
            "\n",
        );
    }

    // line.php: the uppercased title on its background colour, the
    // content, and a blank line after, below marginTop blank lines.
    private function lineView(
        int $marginTop,
        string $bgColor,
        string $fgColor,
        string $title,
        string $content,
    ): string {
        $badge = $title === ''
            ? ''
            : $this->style(
                ' '.Str\uppercase($title).' ',
                'bg='.$bgColor.';fg='.$fgColor,
            ).
            ' ';
        return Str\repeat("\n", $marginTop).'  '.$badge.$content."\n";
    }

    // two-column-detail.php: the first value, a gray dotted leader and the
    // second value, filling the terminal up to 150 columns with the view's
    // two-column margin on each side.
    private function twoColumnDetailView(
        string $first,
        string $second,
    ): string {
        $width = Math\minva(self::terminalWidth(), 150) - 4;
        $used = self::displayWidth($first) +
            1 +
            ($second === '' ? 0 : self::displayWidth($second) + 1);
        $dots = Math\maxva($width - $used, 0);
        return '  '.
            $first.
            ' '.
            $this->style(Str\repeat('.', $dots), 'fg=gray').
            ($second === '' ? '' : ' '.$second).
            '  ';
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
