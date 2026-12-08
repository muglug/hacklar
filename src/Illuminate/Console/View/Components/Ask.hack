namespace Illuminate\Console\View\Components;

// Asks through OutputStyle's prompt. Laravel's $multiline flag is not
// ported: OutputStyle reads one line per answer.
final class Ask extends Component {
    public function render(
        string $question,
        ?string $default = null,
    ): Awaitable<string> {
        return $this->usingQuestionHelper(
            () ==> $this->output->ask($question, $default),
        );
    }
}
