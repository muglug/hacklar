namespace Illuminate\Console\View\Components;

/**
 * A full-width yellow banner with the uppercased message centred between
 * padding lines, as Laravel's alert.php view renders it.
 */
final class Alert extends Component {
    public function render(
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
        return
            $this->renderView('alert', dict['content' => $string], $verbosity);
    }
}
