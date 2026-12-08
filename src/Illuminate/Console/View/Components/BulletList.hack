namespace Illuminate\Console\View\Components;

use namespace HH\Lib\{C, Str, Vec};

// Each element on its own gray line after a "⇂", as Laravel's
// bullet-list.php view renders them.
final class BulletList extends Component {
    public function render(
        vec<string> $elements,
        int $verbosity = 0,
    ): Awaitable<void> {
        $elements = $this->mutateEach($elements, vec[
            (string $value) ==> (
                new Mutators\EnsureDynamicContentIsHighlighted()
            )->apply($value),
            (string $value) ==>
                (new Mutators\EnsureNoPunctuation())->apply($value),
            (string $value) ==>
                (new Mutators\EnsureRelativePaths())->apply($value),
        ]);
        if (C\is_empty($elements)) return $this->renderView('', $verbosity);
        return $this->renderView(
            Str\join(
                Vec\map(
                    $elements,
                    $element ==> '  '.$this->style('⇂ '.$element, 'fg=gray'),
                ),
                "\n",
            ),
            $verbosity,
        );
    }
}
