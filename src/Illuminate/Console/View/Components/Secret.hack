namespace Illuminate\Console\View\Components;

// Asks without echoing the answer. OutputStyle requires a terminal for
// interactive secrets, so Laravel's $fallback flag is not ported.
final class Secret extends Component {
    public function render(string $question): Awaitable<string> {
        return
            $this->usingQuestionHelper(() ==> $this->output->secret($question));
    }
}
