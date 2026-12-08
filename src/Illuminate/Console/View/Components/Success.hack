namespace Illuminate\Console\View\Components;

final class Success extends Component {
    public function render(
        string $string,
        int $verbosity = 0,
    ): Awaitable<void> {
        return
            (new Line($this->output))->render('success', $string, $verbosity);
    }
}
