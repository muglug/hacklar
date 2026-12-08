namespace Illuminate\Console\View\Components;

final class Warn extends Component {
    public function render(
        string $string,
        int $verbosity = 0,
    ): Awaitable<void> {
        return (new Line($this->output))->render('warn', $string, $verbosity);
    }
}
