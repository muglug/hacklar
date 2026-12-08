namespace Illuminate\Console\View\Components;

use namespace HH\Lib\{Math, Str};

// The first value, a gray dotted leader and the second value, filling the
// terminal up to 150 columns, as Laravel's two-column-detail.php view
// renders them.
final class TwoColumnDetail extends Component {
    public function render(
        string $first,
        ?string $second = null,
        int $verbosity = 0,
    ): Awaitable<void> {
        $first = $this->mutate($first, vec[
            (string $value) ==> (
                new Mutators\EnsureDynamicContentIsHighlighted()
            )->apply($value),
            (string $value) ==>
                (new Mutators\EnsureNoPunctuation())->apply($value),
            (string $value) ==>
                (new Mutators\EnsureRelativePaths())->apply($value),
        ]);
        $second = $this->mutate(
            $second ?? '',
            vec[
                (string $value) ==> (
                    new Mutators\EnsureDynamicContentIsHighlighted()
                )->apply($value),
                (string $value) ==>
                    (new Mutators\EnsureRelativePaths())->apply($value),
            ],
        );
        $width = Math\minva(self::terminalWidth(), 150) - 4;
        $used = self::displayWidth($first) +
            1 +
            ($second === '' ? 0 : self::displayWidth($second) + 1);
        $dots = Math\maxva($width - $used, 0);
        return $this->renderView(
            '  '.
            $first.
            ' '.
            $this->style(Str\repeat('.', $dots), 'fg=gray').
            ($second === '' ? '' : ' '.$second),
            $verbosity,
        );
    }
}
