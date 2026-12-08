namespace Illuminate\Console\View\Components;

use namespace HH\Lib\{Math, Str};

type LineStyle =
    shape('bgColor' => string, 'fgColor' => string, 'title' => string);

/**
 * A titled status line: two spaces, the uppercased title on its
 * background colour, the message, and a blank line after, with up to two
 * blank lines before it so that it starts a new block. Laravel's
 * line.php view is rendered inline.
 */
final class Line extends Component {
    const dict<string, LineStyle> STYLES = dict[
        'info' => shape(
            'bgColor' => 'blue',
            'fgColor' => 'white',
            'title' => 'info',
        ),
        'success' => shape(
            'bgColor' => 'green',
            'fgColor' => 'white',
            'title' => 'success',
        ),
        'warn' => shape(
            'bgColor' => 'yellow',
            'fgColor' => 'black',
            'title' => 'warn',
        ),
        'error' => shape(
            'bgColor' => 'red',
            'fgColor' => 'white',
            'title' => 'error',
        ),
    ];

    public function render(
        string $style,
        string $string,
        int $verbosity = 0,
    ): Awaitable<void> {
        $string = $this->mutate($string, vec[
            (string $value) ==> (
                new Mutators\EnsureDynamicContentIsHighlighted()
            )->apply($value),
            (string $value) ==>
                (new Mutators\EnsurePunctuation())->apply($value),
            (string $value) ==>
                (new Mutators\EnsureRelativePaths())->apply($value),
        ]);
        $line = self::STYLES[$style];
        $marginTop = Math\maxva(0, 2 - $this->output->newLinesWritten());
        $title = $line['title'];
        $badge = $title === ''
            ? ''
            : $this->style(
                ' '.Str\uppercase($title).' ',
                'bg='.$line['bgColor'].';fg='.$line['fgColor'],
            ).
            ' ';
        return $this->renderView(
            Str\repeat("\n", $marginTop).'  '.$badge.$string."\n",
            $verbosity,
        );
    }
}
